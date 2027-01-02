#!/bin/bash
# Builds, signs and (optionally) publishes a Pengu release.
#
#   scripts/release.sh                 dry run: build Release, zip, sign, write dist/, print the gh command. Publishes NOTHING.
#   scripts/release.sh --publish       same, then creates the GitHub release (account charchilnama, repo charchilnama/pengu).
#   scripts/release.sh --notes-only    print the CHANGELOG.md section for the current version and exit.
#
# Options: --app <path>   use an existing .app instead of running xcodegen/xcodebuild (also used by tests)
#          --out <dir>    output directory (default dist/)
#          --key <file>   private key (default ~/.pengu-release/ed25519.key; never printed)
#          --version X --build N   override the values read from project.yml (tests)
# Never runs `gh auth login` / `gh auth switch`: the token is taken per command.
set -euo pipefail
cd "$(dirname "$0")/.."
REPO="charchilnama/pengu"
GH_USER="charchilnama"

PUBLISH=0; NOTES_ONLY=0; APP=""; OUT="dist"; KEY="$HOME/.pengu-release/ed25519.key"; VERSION=""; BUILD=""
while [ $# -gt 0 ]; do
  case "$1" in
    --publish) PUBLISH=1 ;;
    --notes-only) NOTES_ONLY=1 ;;
    --app) APP="$2"; shift ;;
    --out) OUT="$2"; shift ;;
    --key) KEY="$2"; shift ;;
    --version) VERSION="$2"; shift ;;
    --build) BUILD="$2"; shift ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
  shift
done

die() { echo "release: $*" >&2; exit 1; }

yml_value() { sed -n "s/^[[:space:]]*$1:[[:space:]]*\"\{0,1\}\([^\" ]*\)\"\{0,1\}[[:space:]]*$/\1/p" project.yml | head -1; }
[ -n "$VERSION" ] || VERSION="$(yml_value MARKETING_VERSION)"
[ -n "$BUILD" ] || BUILD="$(yml_value CURRENT_PROJECT_VERSION)"
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){0,2}(-[0-9A-Za-z.-]+)?$ ]] || die "bad version '$VERSION'"
[[ "$BUILD" =~ ^[0-9]+$ ]] || die "bad build '$BUILD'"

# CHANGELOG.md section "## [X.Y.Z] ..." up to the next "## ".
notes() {
  awk -v v="$VERSION" '
    /^## / { if (on) exit; if (index($0, "## [" v "]") == 1) { on = 1; next } }
    on { print }
  ' CHANGELOG.md | sed -e :a -e '/^[[:space:]]*$/{$d;N;ba' -e '}' | sed '/./,$!d'
}
NOTES="$(notes)"
if [ "$NOTES_ONLY" = 1 ]; then printf '%s\n' "$NOTES"; [ -n "$NOTES" ] || exit 1; exit 0; fi
[ -n "$NOTES" ] || die "CHANGELOG.md has no '## [$VERSION]' section"
[ -f "$KEY" ] || die "no signing key at $KEY (run scripts/gen-update-key.sh)"
[ "$(stat -f '%Lp' "$KEY")" = "600" ] || die "signing key must be mode 600"

TMP="${TMPDIR:-/tmp}"
SIGN="$TMP/pengu-releasesign"
swiftc -O -swift-version 6 -o "$SIGN" tools/releasesign/main.swift Sources/Pengu/Update/UpdateLogic.swift

BUILT=0
if [ -z "$APP" ]; then
  BUILT=1
  command -v xcodegen >/dev/null || die "xcodegen not found"
  xcodegen generate >/dev/null
  xcodebuild -project Pengu.xcodeproj -scheme Pengu -configuration Release -derivedDataPath build/release-dd ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build >"$TMP/pengu-release-build.log" 2>&1 \
    || { tail -30 "$TMP/pengu-release-build.log" >&2; die "xcodebuild failed (log: $TMP/pengu-release-build.log)"; }
  APP="build/release-dd/Build/Products/Release/Pengu.app"
fi
[ -d "$APP" ] || die "no app at $APP"
PLIST="$APP/Contents/Info.plist"
[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PLIST")" = "com.charchil.pengu" ] || die "wrong bundle id in the app"
[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")" = "$VERSION" ] || die "app version differs from $VERSION (run xcodegen/rebuild)"
[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")" = "$BUILD" ] || die "app build differs from $BUILD"
/usr/libexec/PlistBuddy -c 'Print :PenguUpdatePublicKey' "$PLIST" >/dev/null 2>&1 || die "app has no PenguUpdatePublicKey"
codesign --verify --deep --strict "$APP" || die "app signature does not verify"
if [ "$BUILT" = 1 ]; then
  for bin in "$APP/Contents/MacOS/Pengu" "$APP/Contents/MacOS/pengu-hook"; do
    archs=" $(lipo -archs "$bin") "
    case "$archs" in *" arm64 "*) ;; *) die "$(basename "$bin") has no arm64 build" ;; esac
    case "$archs" in *" x86_64 "*) ;; *) die "$(basename "$bin") has no Intel (x86_64) build" ;; esac
  done
fi
PUB="$("$SIGN" pubkey "$KEY")"
[ "$(/usr/libexec/PlistBuddy -c 'Print :PenguUpdatePublicKey' "$PLIST")" = "$PUB" ] || die "the key in the app is not the public half of $KEY"
MINOS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$PLIST" 2>/dev/null || echo 15.0)"

mkdir -p "$OUT"
ZIP="$OUT/Pengu-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
SIGOUT="$("$SIGN" sign "$KEY" "$ZIP" "$VERSION" "$BUILD")"
SHA="$(printf '%s\n' "$SIGOUT" | sed -n 's/^sha256=//p')"
SIZE="$(printf '%s\n' "$SIGOUT" | sed -n 's/^size=//p')"
SIG="$(printf '%s\n' "$SIGOUT" | sed -n 's/^signature=//p')"
[ -n "$SHA" ] && [ -n "$SIZE" ] && [ -n "$SIG" ] || die "signing failed"

URL="https://github.com/$REPO/releases/download/v$VERSION/Pengu-$VERSION.zip"
printf '%s\n' "$NOTES" > "$OUT/notes.md"
V="$VERSION" B="$BUILD" M="$MINOS" U="$URL" S="$SHA" Z="$SIZE" G="$SIG" D="$(date -u +%Y-%m-%dT%H:%M:%SZ)" N="$OUT/notes.md" \
python3 -I - > "$OUT/latest.json" <<'PY'
import json, os
e = os.environ
print(json.dumps({"version": e["V"], "build": int(e["B"]), "minOS": e["M"], "url": e["U"], "sha256": e["S"],
                  "size": int(e["Z"]), "signature": e["G"], "notes": open(e["N"]).read().strip(), "published": e["D"]}, indent=2))
PY
"$SIGN" verify "$PUB" "$ZIP" "$VERSION" "$BUILD" "$SIG" | grep -q '^OK$' || die "self-check: signature does not verify"

echo "release: $VERSION ($BUILD)"
echo "  zip      $ZIP"
echo "  sha256   $SHA"
echo "  size     $SIZE"
echo "  manifest $OUT/latest.json"
echo "  notes    $OUT/notes.md"

PRE=()
case "$VERSION" in *-*) PRE=(--prerelease) ;; esac
if [ "$PUBLISH" = 0 ]; then
  echo "dry run: nothing published. To publish run: scripts/release.sh --publish"
  echo "  would run: GH_TOKEN=\$(gh auth token --user $GH_USER) gh release create v$VERSION $ZIP $OUT/latest.json --repo $REPO --title \"Pengu $VERSION\" --notes-file $OUT/notes.md ${PRE[*]:-}"
  exit 0
fi

# Identity check as its own step, never chained into the write.
TOKEN="$(gh auth token --user "$GH_USER")" || die "no gh token for $GH_USER"
WHO="$(GH_TOKEN="$TOKEN" gh api user --jq '.login')" || die "cannot identify the gh user"
[ "$WHO" = "$GH_USER" ] || die "gh identity is '$WHO', expected $GH_USER"
GH_TOKEN="$TOKEN" gh release create "v$VERSION" "$ZIP" "$OUT/latest.json" --repo "$REPO" --title "Pengu $VERSION" --notes-file "$OUT/notes.md" ${PRE[@]+"${PRE[@]}"}
echo "published v$VERSION"
