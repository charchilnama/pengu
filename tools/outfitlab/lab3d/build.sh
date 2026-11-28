#!/bin/sh
# Offscreen 3D outfit harness: renders the real PenguinRenderer (fur + 3D accessories) to PNG turntable sheets in ../out/3d/.
# Never touches the screen or the running app. Usage: ./lab3d items | combos | one <id[,id...]> | time
cd "$(dirname "$0")" && swiftc -O -swift-version 5 main.swift ../../../Sources/Pengu/Render/*.swift ../../../Sources/Pengu/Pet/PetTypes.swift ../../../Sources/Pengu/Pet/PetGeometry.swift ../../../Sources/Pengu/Brain/Reactions/ReactionCore.swift -o lab3d
