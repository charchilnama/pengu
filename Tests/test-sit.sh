#!/bin/sh
# Sitting pose transitions + carry pendulum (pure logic, Brain/SitCarry.swift).
set -e
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/sit-tests"
swiftc -O -swift-version 5 -parse-as-library SitTests.swift ../Sources/Pengu/Brain/SitCarry.swift ../Sources/Pengu/Brain/BrainMath.swift \
  ../Sources/Pengu/Brain/Reactions/BeatDanceGroove.swift ../Sources/Pengu/Music/BeatLogic.swift ../Sources/Pengu/Music/MusicLogic.swift \
  ../Sources/Pengu/Brain/Reactions/ReactionCore.swift ../Sources/Pengu/Brain/Reactions/BeatDance.swift \
  ../Sources/Pengu/Brain/Reactions/DanceReaction.swift -o "$OUT"
"$OUT"
