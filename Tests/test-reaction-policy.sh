#!/bin/sh
# Unit tests for Sources/Pengu/Brain/ReactionPolicy.swift (mapping, cooldowns, priorities, gating; plain swiftc; prints PASS).
set -e
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/reaction-policy-tests"
swiftc -O -swift-version 5 -parse-as-library ReactionPolicyTests.swift ../Sources/Pengu/Brain/ReactionPolicy.swift -o "$OUT"
"$OUT"
