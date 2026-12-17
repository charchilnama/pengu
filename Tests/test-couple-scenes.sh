#!/bin/sh
# Every scene in CoupleEpisodes.all must have a clip for him and for her (".play(base:)" = "<base>" or "<base>-him"/"<base>-her")
# and every clip its "-l" mirrored twin. Compiles the brain, reactions and scene sources (like tools/brainlab). Slow (~1 min).
cd "$(dirname "$0")/.." || exit 1
OUT="${TMPDIR:-/tmp}/couple-scenes-check"
S=Sources/Pengu
swiftc -O -swift-version 5 -parse-as-library Tests/CoupleScenesCheck.swift tools/brainlab/SoundStub.swift \
  $S/Render/*.swift $S/Pet/PetTypes.swift $S/Pet/PetGeometry.swift $S/Pet/CoupleLogic.swift $S/Pet/CoupleEpisode*.swift \
  $S/Brain/*.swift $S/Brain/Reactions/*.swift $S/Music/MusicLogic.swift $S/Music/BeatLogic.swift \
  $(find $S/Effects -name "*.swift") -o "$OUT" 2>&1 | grep "error" && { echo "FAILED to compile (another agent's file may be mid-edit)"; exit 1; }
"$OUT"
