#!/bin/sh
# Builds + runs the WP5 props sheet -> tools/brainlab/out/props-sheet.png
# Compiles from a snapshot of the sources so edits by other agents mid-build cannot break it.
cd "$(dirname "$0")" || exit 1
here=$(pwd); snap=$(mktemp -d)
mkdir -p "$snap/Sources" "$snap/tools/brainlab/propsheet" "$snap/tools/brainlab/out"
cp -R ../../../Sources/Pengu "$snap/Sources/Pengu"; cp main.swift "$snap/tools/brainlab/propsheet/"; cp ../SoundStub.swift "$snap/tools/brainlab/"
cd "$snap/tools/brainlab/propsheet" || exit 1
S=../../../Sources/Pengu
swiftc -O -swift-version 5 main.swift $S/Render/*.swift $S/Pet/PetTypes.swift $S/Pet/PetGeometry.swift $S/Brain/*.swift $S/Brain/Reactions/*.swift $S/Music/MusicLogic.swift $S/Music/BeatLogic.swift $(find $S/Effects -name "*.swift") ../SoundStub.swift -o propsheet-bin 2>&1 | grep -E "error" | head -20
if [ -x propsheet-bin ]; then
  # binary resolves proj root for Resources from its own path; run a copy placed in the real folder
  cp propsheet-bin "$here/propsheet-bin" && "$here/propsheet-bin" >/dev/null 2>&1; echo built
fi
rm -rf "$snap"
