#!/bin/sh
# ./render.sh [clip|all]  -> frames, sheet, VP9-alpha webm (video/assets/pengu/<clip>.webm) and manifest_falls.json
# Needs ./build.sh first. Clips: held_swing throw_fly fall_cool fall_plane (+ fall_plane_wide) land_love
cd "$(dirname "$0")" || exit 1
A=../../video/assets/pengu
./filmfalls "${1:-all}" || exit 1
for d in $A/held_swing $A/throw_fly $A/fall_cool $A/fall_plane $A/fall_plane_wide $A/land_love; do
  [ -d "$d" ] || continue
  [ "$1" = "" ] || [ "$1" = all ] || case "$d" in */"$1"|*/"$1"_wide) ;; *) continue ;; esac
  n=$(basename "$d")
  /opt/homebrew/bin/ffmpeg -y -loglevel error -framerate 30 -i "$d/%04d.png" -c:v libvpx-vp9 -pix_fmt yuva420p -b:v 0 -crf 24 -auto-alt-ref 0 "$A/$n.webm"
done
python3 -I - <<'PY'
import json,glob,os
names=["held_swing","throw_fly","fall_cool","fall_plane","fall_plane_wide","land_love"]
out=[json.load(open(f"out/{n}.json")) for n in names if os.path.exists(f"out/{n}.json")]
json.dump(out,open("../../video/assets/pengu/manifest_falls.json","w"),indent=2)
PY
