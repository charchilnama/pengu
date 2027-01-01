#!/bin/sh
# ContactKit (couple scene contact pose fragments): documented sign conventions hold, amount 0 is neutral, fragments add.
cd "$(dirname "$0")/.." || exit 1
OUT="${TMPDIR:-/tmp}/contactkit-tests"
swiftc -swift-version 6 -parse-as-library -o "$OUT" Sources/Pengu/Brain/Reactions/ContactKit.swift Sources/Pengu/Brain/Reactions/ReactionCore.swift Tests/ContactKitTests.swift 2>&1 | grep error && exit 1
"$OUT"
