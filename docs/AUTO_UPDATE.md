# Auto-update

Pengu has its own small updater (no Sparkle, no third-party code). Code: `Sources/Pengu/Update/`
(`UpdateLogic.swift` pure, `UpdateChecker.swift` network + verify + unpack + controller,
`UpdateInstaller.swift` swap script, `UpdatesGroup.swift` the About page box). Release tooling:
`scripts/gen-update-key.sh`, `scripts/release.sh`, `tools/releasesign/`. Tests: `Tests/test-update.sh`.

## How it works
1. At launch (after 20 s) and then about every 24 h, never more than once per 6 h automatically, Pengu fetches
   `https://github.com/charchilnama/pengu/releases/latest/download/latest.json` (no auth, no cookies, 15 s timeout,
   user agent `Pengu-Updater/<version>`, nothing personal sent). Toggle: About > Updates > "Check automatically"
   (`pengu.pref.updateCheck`, default on). "Check for updates" and the menu item "Check for Updates…" always work.
2. `latest.json` holds version, build, minOS, zip url (https only), sha256, size, Ed25519 signature, notes, date.
   Parsing is strict (missing field, wrong JSON type, bad hash/base64/url = rejected).
3. The signature covers `pengu-update|<version>|<build>|<sha256>|<size>` and is checked with the public key in the app
   (Info.plist `PenguUpdatePublicKey`) BEFORE anything is downloaded.
4. Newer = higher version, or same version and higher build; pre-releases sort below the release. Never downgrades.
   `minOS` above this Mac shows "needs macOS X". "Skip this version" is remembered (`pengu.update.skippedVersion`);
   a manual check shows it again.
5. "Install and relaunch" (never automatic): downloads the zip to a fresh temp dir, checks size + sha256, unpacks with
   `ditto -x -k`, requires exactly one `.app` whose bundle id is `com.charchil.pengu`, version and build equal the manifest,
   and `codesign --verify --deep --strict` passes. Nothing from the zip runs before these checks.
6. The verified app is copied next to the running one as `<name>-new.app` (same volume), then a small detached `sh`
   script (temp dir, mode 0700) waits for Pengu's pid to exit, moves the old app to `<name>-previous.app` (one
   generation; the older one is deleted), moves the new one in (rollback if a move fails), clears quarantine
   (`xattr -dr com.apple.quarantine`), and `open`s it. Log: `~/Library/Logs/Pengu/update.log`.
7. If the app's folder is not writable (for example a DMG, or App Translocation) Pengu says "Move Pengu to /Applications
   or make the folder writable" with a link to the release page. It never asks for an admin password.
8. "Go back to previous version" (shown when `<name>-previous.app` exists) swaps the two bundles back.
9. While the repo is private (or no release exists) GitHub answers 404/403: the status shows "Can't check right now",
   nothing is logged, and the next try is 24 h later. Making the repo public needs no app change.

## Keys
- `scripts/gen-update-key.sh` creates an Ed25519 key once at `~/.pengu-release/ed25519.key` (dir 0700, file 0600) and
  prints only the public key. It never overwrites an existing key. The private key is never in the repo, printed or logged.
- Public key (in `project.yml` as `PenguUpdatePublicKey`): `nVYiJZln5Snv5xBVtTUpZM7F+fz/c0167IiMtZhRS3c=`
- Back the private key up somewhere safe (password manager). If it is lost, installed copies can never verify a new key:
  you would ship a new key inside a manually installed build. If it leaks, anyone can sign an update: rotate the same way.
- `tools/releasesign`: `keygen`, `pubkey`, `sign <key> <zip> <version> <build>`, `verify <pub> <zip> <version> <build> <sig>`.

## Release procedure
1. Bump `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml` (the build number must always go up).
2. Add a `## [x.y.z] - date` section to `CHANGELOG.md` (it becomes the release notes).
3. Run all `Tests/test-*.sh`.
4. `scripts/release.sh` (dry run): runs xcodegen + xcodebuild Release, checks the app (bundle id, version, key matches),
   zips with `ditto -c -k --sequesterRsrc --keepParent`, signs, writes `dist/Pengu-<version>.zip`, `dist/latest.json`,
   `dist/notes.md`, self-verifies, prints the `gh` command. Publishes nothing.
5. Optionally test: copy the dry-run build into a scratch folder and run it (`build/` or `/Applications`).
6. `scripts/release.sh --publish`: creates the GitHub release `v<version>` in `charchilnama/pengu` with the zip and
   `latest.json` (token taken per command from `gh auth token --user charchilnama`; it never logs in or switches).
7. Run the previous version and press "Check for updates" to see it offered, then "Install and relaunch".
`latest.json` only moves when a release is created, because `/releases/latest/download/` points at the newest
non-prerelease. To pull a bad release, delete it on GitHub (or publish a higher fixed build).

## Gatekeeper and permissions (read this)
- Pengu is ad-hoc signed (no Developer ID, no notarization). An update installed by Pengu itself carries no
  quarantine flag (Pengu downloads it with URLSession, which does not set one, and the script also clears it), so
  Gatekeeper does not prompt for updates.
- The first manual download of the zip from GitHub in a browser DOES get quarantined: macOS may refuse to open it;
  use right-click > Open (or System Settings > Privacy & Security > Open Anyway). A Developer ID + notarization later
  removes this.
- Microphone, audio capture and speech permissions are tied to the app's code identity. An ad-hoc signature has no
  stable identity (it is a hash of the binary), so macOS can treat each new build as a different app and ask again.
  Expect those prompts after an update until the app is signed with a stable Developer ID.
- `<name>-previous.app` stays next to the app (Spotlight may list it). Delete it any time.

## What is unverified
- No live update was ever performed: not against GitHub, not replacing the real running app, not the relaunch.
  Tested: the pure logic, the full download/verify/unpack path against a fake signed release over `file://`, the swap
  script run in a sandbox (swap, rollback, revert) with `open` stubbed out, `release.sh` dry run with a fake app.
- Not tested: the UI, the 404/403 handling against real GitHub (only the status-code mapping is coded), redirects to
  GitHub's CDN, behaviour when the app runs from `/Applications` owned by another user, App Translocation paths,
  Pengu being slow to quit (script waits up to 30 s, then gives up and cleans up).
- `xcodebuild` and `xcodegen` were not run for this work; `project.yml` now uses `$(MARKETING_VERSION)` and
  `$(CURRENT_PROJECT_VERSION)` for the Info.plist version keys, which must be confirmed in the first build.
