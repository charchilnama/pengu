#!/bin/sh
# Offscreen TRANSPARENT film-clip renderer for the fall / drag scenes (Metal penguin + CoreGraphics overlay), 3x (600x720).
# Usage: ./build.sh && ./filmfalls <held_swing|throw_fly|fall_cool|fall_plane|land_love|all>   (see render.sh for webm + manifest)
cd "$(dirname "$0")" && swiftc -O -swift-version 5 main.swift ../outfitlab/stub.swift ../../Sources/Pengu/Render/*.swift ../../Sources/Pengu/Pet/PetTypes.swift ../../Sources/Pengu/Pet/PetGeometry.swift ../../Sources/Pengu/Brain/*.swift ../../Sources/Pengu/Brain/Reactions/*.swift ../../Sources/Pengu/Music/MusicLogic.swift ../../Sources/Pengu/Music/BeatLogic.swift $(find ../../Sources/Pengu/Effects -name '*.swift' 2>/dev/null) -o filmfalls
