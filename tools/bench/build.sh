#!/bin/sh
# Offscreen test bench for the penguin renderer (shot / bench / window). Uses the app's Render sources.
cd "$(dirname "$0")" && swiftc -O -swift-version 5 main.swift ../../Sources/Pengu/Render/*.swift ../../Sources/Pengu/Pet/PetGeometry.swift ../../Sources/Pengu/Brain/Reactions/ReactionCore.swift -o penguin-bench
