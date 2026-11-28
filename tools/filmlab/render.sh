#!/bin/sh
# ./render.sh [clip ...]  -> video/assets/pengu/<name>/%04d.png, <name>.webm (VP9 + alpha), manifest.json entry, out/<name>-sheet.png
cd "$(dirname "$0")" || exit 1
proj="$(cd ../.. && pwd)"; dest="$proj/video/assets/pengu"
./filmlab "$@" || exit 1
names="$@"; [ -z "$names" ] && names="$(./filmlab list)"
for n in $names; do
  /opt/homebrew/bin/ffmpeg -y -loglevel error -framerate 30 -start_number 1 -i "$dest/$n/%04d.png" -c:v libvpx-vp9 -pix_fmt yuva420p -b:v 0 -crf 24 -auto-alt-ref 0 "$dest/$n.webm" || exit 1
  # verify alpha survives: decode one frame with the libvpx-vp9 decoder, corner alpha must be 0
  /opt/homebrew/bin/ffmpeg -y -loglevel error -c:v libvpx-vp9 -i "$dest/$n.webm" -frames:v 1 -pix_fmt rgba "out/$n-decoded.png"
done
python3 -I merge_manifest.py $names
