#!/bin/sh
# Unit tests for Sources/Pengu/Brain/BrainMath.swift (plain swiftc; prints PASS).
set -e
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/brain-math-tests"
swiftc -O -swift-version 5 -parse-as-library BrainMathTests.swift ../Sources/Pengu/Brain/BrainMath.swift -o "$OUT"
"$OUT"
