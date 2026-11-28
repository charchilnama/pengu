#!/bin/bash
# Compiles PetLogic.swift with its tests and runs them.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${TMPDIR:-/tmp}/pet-logic-tests"
swiftc -swift-version 6 -parse-as-library -o "$OUT" Sources/Pengu/Pet/PetTypes.swift Sources/Pengu/Pet/PetLogic.swift Tests/PetLogicTests.swift
"$OUT"
