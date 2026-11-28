#!/bin/sh
# Unit tests for Sources/Pengu/Effects (Rope, Cloth, scene timelines, pick rule). Plain swiftc; prints PASS.
set -e
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/effects-tests"
swiftc -O -swift-version 5 -parse-as-library EffectsTests.swift ../Sources/Pengu/Render/*.swift ../Sources/Pengu/Pet/PetTypes.swift ../Sources/Pengu/Pet/PetGeometry.swift ../Sources/Pengu/Brain/Reactions/ReactionCore.swift $(find ../Sources/Pengu/Effects -name '*.swift') -o "$OUT"
"$OUT"
