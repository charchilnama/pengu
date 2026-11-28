#!/bin/bash
# Offline export of Pengu's own synthesized sounds to 48 kHz 24-bit stereo WAV (no audio device).
# Usage: tools/soundexport/build.sh [outdir]   (default video/assets/sound)
set -euo pipefail
cd "$(dirname "$0")/../.."
OUT="${TMPDIR:-/tmp}/soundexport"
swiftc -O -swift-version 5 -o "$OUT" Sources/Pengu/Sound/SoundLogic.swift Sources/Pengu/Sound/SoundSynth.swift tools/soundexport/main.swift 2>&1 | grep -v warning || true
"$OUT" "${1:-video/assets/sound}"
