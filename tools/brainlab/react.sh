#!/bin/sh
# Preview reaction clips offscreen:  tools/brainlab/react.sh <tag> <reaction-name>...
# Builds a private binary (brainlab-<tag>) so several people/agents can work at the same time, then writes
# contact sheets to out/react:<name>.png (10 frames across the clip, 140x180 @2x, penguin on a light background).
cd "$(dirname "$0")" || exit 1
tag="$1"; shift
swiftc -O -swift-version 5 main.swift SoundStub.swift ../../Sources/Pengu/Render/*.swift ../../Sources/Pengu/Pet/PetTypes.swift \
  ../../Sources/Pengu/Pet/PetGeometry.swift ../../Sources/Pengu/Brain/*.swift ../../Sources/Pengu/Brain/Reactions/*.swift ../../Sources/Pengu/Music/MusicLogic.swift ../../Sources/Pengu/Music/BeatLogic.swift $(find ../../Sources/Pengu/Effects -name "*.swift") \
  -o "brainlab-$tag" 2>&1 | grep -E "error" ; for n in "$@"; do "./brainlab-$tag" "react:$n"; done
