#!/bin/bash
# Pure-logic tests for sound effects: category mapping, cooldowns, gating (mute / sleep / music / quiet hours / switches),
# volume, event-to-cue mapping, synthesis sanity (length, peak, finite, silent edges), step detection.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${TMPDIR:-/tmp}/sounds-tests"
swiftc -O -swift-version 5 -parse-as-library -o "$OUT" Sources/Pengu/Sound/SoundLogic.swift Sources/Pengu/Sound/SoundEvents.swift Sources/Pengu/Sound/SoundSynth.swift Sources/Pengu/Pet/PetTypes.swift Tests/SoundTests.swift
"$OUT"
