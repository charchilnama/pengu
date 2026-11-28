#!/bin/sh
# Unit tests for the shortcut pure logic (combo encode/decode, validation, reserved combos, conflicts, persistence, gating).
set -e
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/shortcut-tests"
swiftc -O -swift-version 5 -parse-as-library ShortcutTests.swift ../Sources/Pengu/Shortcuts/ShortcutLogic.swift -o "$OUT"
"$OUT"
