#!/bin/sh
# Wardrobe still. usage: build.sh out.png
cd "$(dirname "$0")" && S=../../Sources/Pengu && swiftc -O -swift-version 5 -parse-as-library main.swift stubs.swift $S/UI/Panel/OutfitSection.swift $S/Effects/Outfit/OutfitLogic.swift $S/Effects/Outfit/OutfitStore.swift $S/Effects/Outfit/OutfitItems.swift $S/Effects/FXMath.swift $S/Effects/Art.swift -o panellab && ./panellab "$1"
