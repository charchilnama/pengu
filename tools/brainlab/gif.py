#!/usr/bin/env python3
"""Animated preview of a reaction: python3 tools/brainlab/gif.py <tag> <reaction-name>
Builds a private brainlab binary (tag), renders every frame at 30 fps offscreen, and writes
tools/brainlab/out/<name>-preview.gif (penguin over a sky background) plus out/<name>-keyframes.png (12 evenly spaced frames)."""
import glob, os, subprocess, sys
from PIL import Image, ImageDraw
tag, name = sys.argv[1], sys.argv[2]
here = os.path.dirname(os.path.abspath(__file__)); os.chdir(here)
if not os.path.exists(f"brainlab-{tag}"): subprocess.run(["./react.sh", tag], check=False, capture_output=True)
frames_dir = f"out/gif-{name}"
subprocess.run(["rm", "-rf", frames_dir])
env = dict(os.environ, FRAMES_DIR=frames_dir, FPS="30")
subprocess.run([f"./brainlab-{tag}", f"react:{name}"], env=env, check=True)
files = sorted(glob.glob(f"{frames_dir}/f*.png"))
frames = []
for f in files:
    a = Image.open(f).convert("RGBA")
    bg = Image.new("RGBA", a.size, (0, 0, 0, 255)); d = ImageDraw.Draw(bg)
    for y in range(a.height):
        t = y / a.height; d.line([(0, y), (a.width, y)], fill=(int(120 + 100 * t), int(160 + 60 * t), int(215 - 30 * t), 255))
    bg.alpha_composite(a); frames.append(bg)
pal = [fr.convert("P", palette=Image.ADAPTIVE) for fr in frames]
pal[0].save(f"out/{name}-preview.gif", save_all=True, append_images=pal[1:], duration=33, loop=0, disposal=2)
n = len(frames); pick = [frames[min(n - 1, int(i * (n - 1) / 11))] for i in range(12)]
w, h = pick[0].size; sheet = Image.new("RGB", (w * 6 // 2, h * 2 // 2), (255, 255, 255))
for i, fr in enumerate(pick):
    sheet.paste(fr.convert("RGB").resize((w // 2, h // 2)), ((i % 6) * (w // 2), (i // 6) * (h // 2)))
sheet.save(f"out/{name}-keyframes.png")
print(f"{n} frames -> out/{name}-preview.gif and out/{name}-keyframes.png")
