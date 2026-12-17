#!/bin/sh
# Couple-mode pure logic (CoupleLogic.swift + the scene data model): visit delays, meeting spot, scene selection, mood,
# affinity, reaction mapping, shared walk.
cd "$(dirname "$0")/.." || exit 1
OUT="${TMPDIR:-/tmp}/couple-logic-tests"
swiftc -swift-version 6 -parse-as-library -o "$OUT" Sources/Pengu/Pet/CoupleLogic.swift Sources/Pengu/Pet/CoupleEpisode*.swift Tests/CoupleLogicTests.swift 2>&1 | grep error && exit 1
"$OUT"
