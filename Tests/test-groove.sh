#!/bin/sh
# Groove layer (pure logic): gate, per-state amplitude, crossfade continuity, walk cadence retargeting, bounds,
# reduce-motion scaling, roaming eagerness, pref.
set -e
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/groove-tests"
swiftc -O -swift-version 5 -parse-as-library GrooveTests.swift ../Sources/Pengu/Brain/Reactions/BeatDanceGroove.swift \
  ../Sources/Pengu/Music/BeatLogic.swift ../Sources/Pengu/Music/MusicLogic.swift \
  ../Sources/Pengu/Brain/Reactions/ReactionCore.swift ../Sources/Pengu/Brain/Reactions/BeatDance.swift \
  ../Sources/Pengu/Brain/Reactions/DanceReaction.swift -o "$OUT"
"$OUT"
