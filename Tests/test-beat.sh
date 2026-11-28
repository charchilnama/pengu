#!/bin/sh
# Beat analysis (synthetic audio only: kick/snare/hat click track at 90/120/140 BPM, silence, tempo change) and the
# beat-driven dance pose (bounds, continuity, blend with the fixed dance clip).
set -e
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/beat-tests"
swiftc -O -swift-version 5 -parse-as-library BeatTests.swift ../Sources/Pengu/Music/BeatLogic.swift \
  ../Sources/Pengu/Brain/Reactions/BeatDance.swift ../Sources/Pengu/Brain/Reactions/ReactionCore.swift \
  ../Sources/Pengu/Brain/Reactions/DanceReaction.swift -o "$OUT"
"$OUT"
