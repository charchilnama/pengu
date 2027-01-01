#!/bin/sh
# Preview reaction clips offscreen:  tools/brainlab/react.sh <tag> <reaction-name>...
# Builds a private binary (brainlab-<tag>) so several people/agents can work at the same time, then writes
# contact sheets to out/react:<name>.png (10 frames across the clip, 140x180 @2x, penguin on a light background).
# If Reactions/ContactLabClips.swift exists but CoupleReactions.swift does not list it yet, a patched temporary copy of
# CoupleReactions.swift (adds ContactLabClips.all to CoupleClips.all) is compiled instead, so lab clips work before wiring.
cd "$(dirname "$0")" || exit 1
tag="$1"; shift
R=../../Sources/Pengu/Brain/Reactions
CR="$R/*.swift"
TMPD=""
if [ -f "$R/ContactLabClips.swift" ] && ! grep -q "ContactLabClips" "$R/CoupleReactions.swift"; then
  TMPD=$(mktemp -d "${TMPDIR:-/tmp}/brainlab-cr.XXXXXX")
  sed 's/+ FaceLabClips.all/+ FaceLabClips.all + ContactLabClips.all/' "$R/CoupleReactions.swift" > "$TMPD/CoupleReactions.swift"
  CR="$(ls $R/*.swift | grep -v '/CoupleReactions.swift$' | tr '\n' ' ') $TMPD/CoupleReactions.swift"
fi
swiftc -O -swift-version 5 main.swift SoundStub.swift ../../Sources/Pengu/Render/*.swift ../../Sources/Pengu/Pet/PetTypes.swift \
  ../../Sources/Pengu/Pet/PetGeometry.swift ../../Sources/Pengu/Brain/*.swift $CR ../../Sources/Pengu/Music/MusicLogic.swift ../../Sources/Pengu/Music/BeatLogic.swift $(find ../../Sources/Pengu/Effects -name "*.swift") \
  -o "brainlab-$tag" 2>&1 | grep -E "error" ; [ -n "$TMPD" ] && rm -rf "$TMPD"
for n in "$@"; do "./brainlab-$tag" "react:$n"; done
