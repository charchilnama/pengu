#!/bin/sh
# Unit tests for the chat pure logic (prompt, CLI args, stream-json parsing, path quoting, history, dictation merge).
set -e
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/chat-tests"
swiftc -O -swift-version 5 -parse-as-library ChatTests.swift ../Sources/Pengu/Chat/ChatLogic.swift -o "$OUT"
"$OUT"
