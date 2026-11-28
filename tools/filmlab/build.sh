#!/bin/sh
# Offscreen film renderer: real PenguinRenderer + PenguinBrain reactions + 3D outfits + sprite pass -> transparent 600x720 PNG sequences.
# Usage: ./build.sh   then   ./render.sh [clip ...]   (no names = all clips; ./filmlab list prints the names)
cd "$(dirname "$0")" && swiftc -O -swift-version 5 main.swift ../outfitlab/stub.swift ../../Sources/Pengu/Render/*.swift ../../Sources/Pengu/Pet/PetTypes.swift ../../Sources/Pengu/Pet/PetGeometry.swift ../../Sources/Pengu/Brain/*.swift ../../Sources/Pengu/Brain/Reactions/*.swift ../../Sources/Pengu/Music/MusicLogic.swift ../../Sources/Pengu/Music/BeatLogic.swift $(find ../../Sources/Pengu/Effects -name "*.swift") -o filmlab
