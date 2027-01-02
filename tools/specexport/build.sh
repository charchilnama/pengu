#!/bin/sh
# Builds the golden-data exporter `specexport` (Swift, no third-party dependencies, no app launch).
# Usage: tools/specexport/build.sh && tools/specexport/specexport [output-dir]   (default output: windows/spec)
set -e
cd "$(dirname "$0")"
S=../../Sources/Pengu
swiftc -O -swift-version 5 \
  main.swift Json.swift ExportParams.swift ExportReactions.swift ExportPet.swift ExportMisc.swift ExportAtlas.swift \
  $S/Render/*.swift \
  $S/Pet/PetTypes.swift $S/Pet/PetGeometry.swift $S/Pet/PetLogic.swift $S/Pet/PetFlight.swift \
  $S/Brain/BrainMath.swift $S/Brain/SitCarry.swift $S/Brain/Reactions/*.swift \
  $S/Music/MusicLogic.swift $S/Music/BeatLogic.swift \
  $S/Sound/SoundLogic.swift $S/Sound/SoundSynth.swift \
  $S/Update/UpdateLogic.swift \
  $S/Agents/HookTimeouts.swift $S/Agents/HookInstaller.swift $S/Agents/ClaudeSettingsFile.swift \
  $S/Agents/Codex/CodexHooksFile.swift $S/Agents/Antigravity/AntigravityHooksFile.swift \
  -o specexport
