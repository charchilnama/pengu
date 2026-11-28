#!/bin/bash
# Builds and runs the warm-engine lab (real output device, inaudible).
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="${TMPDIR:-/tmp}/soundlab"
swiftc -O -swift-version 5 -o "$OUT" Sources/Pengu/Sound/SoundLogic.swift Sources/Pengu/Sound/SoundSynth.swift tools/soundlab/main.swift 2>&1 | grep -v warning || true
"$OUT"
