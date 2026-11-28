#!/bin/sh
# Unit tests for the Recap pure logic (ingest + privacy, caps, day/week boundaries, time zones, streak, text, card policy).
set -e
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/recap-tests"
swiftc -O -swift-version 5 -parse-as-library RecapTests.swift ../Sources/Pengu/Recap/RecapLogic.swift -o "$OUT"
"$OUT"
