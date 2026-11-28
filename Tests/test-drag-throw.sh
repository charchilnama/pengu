#!/bin/sh
# Unit tests for the drag / throw visuals (Effects/Throw): shake detection, mood, dizzy rule, comic text, scene timelines.
set -e
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/drag-throw-tests"
swiftc -O -swift-version 5 -parse-as-library DragThrowTests.swift ../Sources/Pengu/Render/*.swift ../Sources/Pengu/Pet/PetTypes.swift ../Sources/Pengu/Pet/PetGeometry.swift ../Sources/Pengu/Pet/PetLogic.swift ../Sources/Pengu/Pet/PetFlight.swift ../Sources/Pengu/Brain/Reactions/ReactionCore.swift $(find ../Sources/Pengu/Effects -name '*.swift') -o "$OUT"
"$OUT"
