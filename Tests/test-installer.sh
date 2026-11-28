#!/bin/bash
# Compiles the settings-file + hook-installer logic with its tests (temp dirs only) and runs them.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="${TMPDIR:-/tmp}/installer-tests"
swiftc -swift-version 6 -parse-as-library -o "$OUT" \
  Sources/Pengu/Agents/ClaudeSettingsFile.swift Sources/Pengu/Agents/HookInstaller.swift Sources/Pengu/Agents/HookTimeouts.swift Tests/InstallerTests.swift
"$OUT"
