#!/bin/sh
# BeatKit (couple scene timing helpers): hit-stop remap is monotone, continuous, neutral at the ends; envelopes behave.
cd "$(dirname "$0")/.." || exit 1
OUT="${TMPDIR:-/tmp}/beatkit-tests"
swiftc -swift-version 6 -parse-as-library -o "$OUT" Sources/Pengu/Brain/Reactions/BeatKit.swift Tests/BeatKitTests.swift 2>&1 | grep error && exit 1
"$OUT"
