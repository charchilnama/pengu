#!/bin/sh
# Transparent 3x card stills for the film. usage: build.sh [outdir]
cd "$(dirname "$0")" && swiftc -O -swift-version 5 main.swift ../StubStore.swift \
  ../../../Sources/Pengu/Agents/AgentContract.swift ../../../Sources/Pengu/Agents/DiffEngine.swift \
  ../../../Sources/Pengu/UI/AgentCardViews.swift -o stills && ./stills "${1:-out-stills}"
