#!/bin/sh
# Session -> screen matching (pure): window titles vs project names, ambiguity, fallbacks.
cd "$(dirname "$0")/.." || exit 1
OUT="${TMPDIR:-/tmp}/session-screen-test"
swiftc -O -swift-version 5 -parse-as-library Tests/SessionScreenTests.swift Sources/Pengu/Agents/SessionScreen.swift Sources/Pengu/Agents/AgentContract.swift Sources/Pengu/Agents/TerminalJump.swift Sources/Pengu/Agents/DiffEngine.swift \
  -o "$OUT" 2>&1 | grep "error" && { echo "FAILED to compile"; exit 1; }
"$OUT"
