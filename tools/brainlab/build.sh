#!/bin/sh
# Offscreen harness: drives PenguinBrain with scripted PetMotion and renders contact sheets to out/.
cd "$(dirname "$0")" && swiftc -O -swift-version 5 main.swift SoundStub.swift ../../Sources/Pengu/Render/*.swift ../../Sources/Pengu/Pet/PetTypes.swift ../../Sources/Pengu/Pet/PetGeometry.swift ../../Sources/Pengu/Brain/*.swift ../../Sources/Pengu/Brain/Reactions/*.swift ../../Sources/Pengu/Music/MusicLogic.swift ../../Sources/Pengu/Music/BeatLogic.swift $(find ../../Sources/Pengu/Effects -name "*.swift") -o brainlab
