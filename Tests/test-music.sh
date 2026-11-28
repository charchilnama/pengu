#!/bin/sh
# Unit tests for the music-dance pure logic (player precedence, audio debounce, dance cycle, gating).
set -e
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/music-tests"
swiftc -O -swift-version 5 -parse-as-library MusicTests.swift ../Sources/Pengu/Music/MusicLogic.swift -o "$OUT"
"$OUT"
