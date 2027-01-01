#!/bin/sh
# Unit + end-to-end tests for the auto-updater (versions, manifest, signatures, policy, installer script, fake release
# over file://). No network, no GitHub, never touches the real app. Plain swiftc; prints PASS.
set -e
cd "$(dirname "$0")"
U=../Sources/Pengu/Update
OUT="${TMPDIR:-/tmp}/update-tests"
swiftc -O -swift-version 6 -parse-as-library UpdateTests.swift $U/UpdateLogic.swift $U/UpdateChecker.swift $U/UpdateInstaller.swift \
  ../Sources/Pengu/Support/PenguLog.swift -o "$OUT"
"$OUT"

# --- scripts/release.sh dry run against a fake app and a throwaway key (no xcodebuild, no GitHub, nothing published) ---
cd ..
T="$(mktemp -d "${TMPDIR:-/tmp}/pengu-release-test.XXXXXX")"
trap 'rm -rf "$T"' EXIT
SIGN="${TMPDIR:-/tmp}/pengu-releasesign-test"
swiftc -O -swift-version 6 -o "$SIGN" tools/releasesign/main.swift Sources/Pengu/Update/UpdateLogic.swift
KEY="$T/k/ed25519.key"
PUB="$("$SIGN" keygen "$KEY")"
[ "$(stat -f '%Lp' "$KEY")" = "600" ] || { echo "FAIL key mode"; exit 1; }
[ "$("$SIGN" keygen "$KEY" 2>/dev/null)" = "$PUB" ] || { echo "FAIL keygen must not overwrite"; exit 1; }
APP="$T/Pengu.app"; mkdir -p "$APP/Contents/MacOS"
printf '#!/bin/sh\nexit 0\n' > "$APP/Contents/MacOS/Pengu"; chmod +x "$APP/Contents/MacOS/Pengu"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.charchil.pengu</string><key>CFBundleExecutable</key><string>Pengu</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string><key>CFBundleVersion</key><string>1</string>
<key>PenguUpdatePublicKey</key><string>$PUB</string></dict></plist>
PL
codesign --force --sign - "$APP" >/dev/null 2>&1
OUT_TXT="$(scripts/release.sh --app "$APP" --out "$T/dist" --key "$KEY" --version 0.1.0 --build 1)" || { echo "$OUT_TXT"; echo "FAIL release dry run"; exit 1; }
echo "$OUT_TXT" | grep -q "dry run: nothing published" || { echo "FAIL dry run message"; exit 1; }
[ -f "$T/dist/Pengu-0.1.0.zip" ] && [ -f "$T/dist/latest.json" ] || { echo "FAIL dist files"; exit 1; }
python3 -I -c "import json,sys; d=json.load(open('$T/dist/latest.json')); assert d['version']=='0.1.0' and d['build']==1 and d['size']>0 and len(d['sha256'])==64 and d['url'].endswith('/v0.1.0/Pengu-0.1.0.zip') and d['notes']" \
  || { echo "FAIL manifest content"; exit 1; }
SIGV="$(python3 -I -c "import json; print(json.load(open('$T/dist/latest.json'))['signature'])")"
[ "$("$SIGN" verify "$PUB" "$T/dist/Pengu-0.1.0.zip" 0.1.0 1 "$SIGV")" = "OK" ] || { echo "FAIL release signature"; exit 1; }
[ "$("$SIGN" verify "$PUB" "$T/dist/Pengu-0.1.0.zip" 0.1.1 1 "$SIGV")" = "INVALID" ] || { echo "FAIL signature must bind the version"; exit 1; }
scripts/release.sh --app "$APP" --out "$T/d2" --key "$KEY" --version 9.9.9 >/dev/null 2>&1 && { echo "FAIL missing changelog section must stop the release"; exit 1; }
bash -n scripts/release.sh && bash -n scripts/gen-update-key.sh || { echo "FAIL shell syntax"; exit 1; }
echo "release script PASS"
