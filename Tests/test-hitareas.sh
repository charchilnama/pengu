#!/bin/bash
# Numeric hit-area test for the head items (beanie, tophat, headphones, party hat). Compiles PetGeometry (with the
# renderer's matrix helpers) and the measured extents from tools/outfitlab/lab3d. No window, no GPU use.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${TMPDIR:-/tmp}/hitarea-tests"
swiftc -swift-version 5 -parse-as-library -o "$OUT" Sources/Pengu/Render/*.swift Sources/Pengu/Pet/PetTypes.swift \
  Sources/Pengu/Pet/PetGeometry.swift Sources/Pengu/Brain/Reactions/ReactionCore.swift Tests/HitAreaTests.swift
"$OUT"
