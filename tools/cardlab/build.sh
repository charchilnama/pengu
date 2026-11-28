#!/bin/sh
# Offscreen harness: renders the agent card views to PNGs in out/ (stub SessionStore, fixture data).
cd "$(dirname "$0")" && swiftc -O -swift-version 5 main.swift StubStore.swift \
  ../../Sources/Pengu/Agents/AgentContract.swift ../../Sources/Pengu/Agents/DiffEngine.swift \
  ../../Sources/Pengu/UI/AgentCardViews.swift -o cardlab && ./cardlab
