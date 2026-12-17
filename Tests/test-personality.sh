#!/bin/sh
# Couple personality (him / her) + names + voice pitch resampling (pure logic).
set -e
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/personality-tests"
swiftc -O -swift-version 5 -parse-as-library PersonalityTests.swift ../Sources/Pengu/Brain/CouplePersonality.swift \
  ../Sources/Pengu/Brain/CoupleNames.swift ../Sources/Pengu/Sound/SoundSynth.swift ../Sources/Pengu/Sound/SoundLogic.swift -o "$OUT"
"$OUT"
