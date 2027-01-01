#!/bin/sh
# Unit tests for the agent router / session store / AskQuestion / TerminalJump (plain swiftc; prints PASS).
set -e
cd "$(dirname "$0")"
A=../Sources/Pengu/Agents
OUT="${TMPDIR:-/tmp}/agent-router-tests"
swiftc -O -swift-version 5 -parse-as-library AgentRouterTests.swift \
  $A/AgentContract.swift $A/DiffEngine.swift $A/AgentEventRouter.swift $A/SessionStore.swift $A/SessionScreen.swift \
  $A/AskQuestion.swift $A/TerminalJump.swift $A/Codex/CodexPayloadAdapter.swift $A/Antigravity/AntigravityAdapter.swift ../Sources/Pengu/Brain/ReactionPolicy.swift ../Sources/Pengu/Support/PenguLog.swift \
  ../Sources/Pengu/Recap/RecapLogic.swift ../Sources/Pengu/Recap/RecapRecorder.swift -o "$OUT"
"$OUT"
