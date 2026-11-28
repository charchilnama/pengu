#!/bin/bash
# Compiles PetLogic.swift + PetFlight.swift with the throw/drop physics tests and runs them.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${TMPDIR:-/tmp}/pet-flight-tests"
swiftc -swift-version 6 -parse-as-library -o "$OUT" Sources/Pengu/Pet/PetTypes.swift Sources/Pengu/Pet/PetLogic.swift Sources/Pengu/Pet/PetFlight.swift Tests/PetFlightTests.swift
"$OUT"
