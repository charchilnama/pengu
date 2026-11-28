#!/usr/bin/env python3
"""Measure a reaction clip: python3 tools/brainlab/measure.py <tag> <reaction>
Renders every frame twice at 30 fps (with and without sprites) and reports per-second:
 - face occlusion: % of the face box covered by sprites,
 - edge clipping: frames where sprite pixels touch the window border (cut off),
 - sprite load: share of the window covered by sprites (clutter),
 - sprite-only bounding box vs the window."""
import glob, os, subprocess, sys
from PIL import Image, ImageChops
tag, name = sys.argv[1], sys.argv[2]
here = os.path.dirname(os.path.abspath(__file__)); os.chdir(here)
subprocess.run(["./react.sh", tag], capture_output=True)
def render(dirname, nosprites):
    subprocess.run(["rm", "-rf", dirname])
    env = dict(os.environ, FRAMES_DIR=dirname, FPS="30")
    if nosprites: env["NOSPRITES"] = "1"
    subprocess.run([f"./brainlab-{tag}", f"react:{name}"], env=env, check=True, capture_output=True)
    return sorted(glob.glob(f"{dirname}/f*.png"))
A = render(f"out/m-with-{name}", False); B = render(f"out/m-without-{name}", True)
W, H = Image.open(A[0]).size
# face box: head point in the 200x240 pt window (2x pixels), y up -> image y down
cx, cy = 2 * 100.0, H - 2 * 102.3
fx0, fx1, fy0, fy1 = int(cx - 46), int(cx + 46), int(cy - 40), int(cy + 34)
rows = []
clip_frames = []
def frac(mask, box):
    c = mask.crop(box); return c.histogram()[255] / float(c.width * c.height) * 100
for i, (a, b) in enumerate(zip(A, B)):
    ia = Image.open(a).convert("RGBA"); ib = Image.open(b).convert("RGBA")
    d = ImageChops.difference(ia, ib); r, g, bch, al = d.split()
    m = ImageChops.lighter(ImageChops.lighter(r, g), ImageChops.lighter(bch, al)).point(lambda v: 255 if v > 40 else 0)
    face = frac(m, (fx0, fy0, fx1, fy1))
    spr = frac(m, (0, 0, W, H))
    border = any(m.crop(bx).getbbox() for bx in [(0, 0, W, 3), (0, H - 3, W, H), (0, 0, 3, H), (W - 3, 0, W, H)])
    bb = m.getbbox()
    rows.append((i / 30.0, face, spr, border, bb))
    if border: clip_frames.append(i / 30.0)
print(f"{name}: {len(A)} frames, window {W}x{H} px, face box {fx1-fx0}x{fy1-fy0} px")
print(" t(s)   face-covered%  window-covered%  cut-off  sprite bbox (x0,y0,x1,y1)")
for t, f, s_, b, bb in rows[::6]:
    print(f"{t:5.2f}   {f:6.1f}         {s_:6.1f}          {'YES' if b else ' - '}    {bb}")
worst = max(rows, key=lambda r: r[1]); busiest = max(rows, key=lambda r: r[2])
print(f"WORST face cover: {worst[1]:.1f}% at t={worst[0]:.2f}s | busiest: {busiest[2]:.1f}% of window at t={busiest[0]:.2f}s")
bad = [r for r in rows if r[1] > 12]
print(f"frames with >12% face covered: {len(bad)} ({len(bad)/len(rows)*100:.0f}%), times: {[round(r[0],2) for r in bad][:12]}")
print(f"frames with sprites cut off at the window edge: {len(clip_frames)} times: {[round(t,2) for t in clip_frames][:14]}")
