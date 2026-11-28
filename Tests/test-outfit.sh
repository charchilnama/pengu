#!/bin/sh
# Unit tests for the outfits (Sources/Pengu/Effects/Outfit): slot rules, persistence, scene suppression, random, reset,
# store, overlay effect (fades, springs, frames), art. Plain swiftc; prints PASS.
set -e
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/outfit-tests"
swiftc -O -swift-version 5 -parse-as-library OutfitTests.swift ../Sources/Pengu/Render/*.swift ../Sources/Pengu/Pet/PetTypes.swift ../Sources/Pengu/Pet/PetGeometry.swift ../Sources/Pengu/Brain/Reactions/ReactionCore.swift $(find ../Sources/Pengu/Effects -name '*.swift') -o "$OUT"
"$OUT"
