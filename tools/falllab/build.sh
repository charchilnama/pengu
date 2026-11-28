#!/bin/sh
# Offscreen fall-scene harness: renders the penguin (brain) + the CoreGraphics effects overlay to PNG frames in out/.
cd "$(dirname "$0")" && swiftc -O -swift-version 5 main.swift ../../Sources/Pengu/Render/*.swift ../../Sources/Pengu/Pet/PetTypes.swift ../../Sources/Pengu/Pet/PetGeometry.swift ../../Sources/Pengu/Brain/*.swift ../../Sources/Pengu/Brain/Reactions/*.swift ../../Sources/Pengu/Music/MusicLogic.swift ../../Sources/Pengu/Music/BeatLogic.swift $(find ../../Sources/Pengu/Effects -name '*.swift' 2>/dev/null) -o falllab
