#!/bin/bash
# Compiles the pure pet logic with the customisation tests (settings, size scaling, scaled physics, idle scheduler) and runs them.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${TMPDIR:-/tmp}/customisation-tests"
swiftc -O -swift-version 5 -parse-as-library -o "$OUT" Sources/Pengu/Render/*.swift Sources/Pengu/Brain/Reactions/ReactionCore.swift Sources/Pengu/Pet/PetTypes.swift Sources/Pengu/Pet/PetGeometry.swift Sources/Pengu/Pet/PetLogic.swift Sources/Pengu/Pet/PetFlight.swift Tests/CustomisationTests.swift
"$OUT"
