#!/bin/bash
# Copies the latest Release build into <repo>/build/Pengu.app and relaunches it.
# Quit Pengu only when no permission or question card is waiting (it would drop them).
set -e
REPO="$(cd "$(dirname "$0")/.." && pwd)"
R="$(ls -dt "$HOME"/Library/Developer/Xcode/DerivedData/Pengu-*/Build/Products/Release 2>/dev/null | head -1)"
[ -n "$R" ] && [ -d "$R/Pengu.app" ] || { echo "no Release build found: run xcodegen && xcodebuild -scheme Pengu -configuration Release build"; exit 1; }
pkill -x Pengu || true; sleep 1
rm -rf "$REPO/build/Pengu.app" && mkdir -p "$REPO/build"
cp -R "$R/Pengu.app" "$REPO/build/Pengu.app" && open "$REPO/build/Pengu.app"
sleep 3; pgrep -x Pengu && echo deployed
