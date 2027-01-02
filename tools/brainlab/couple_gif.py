#!/usr/bin/env python3
"""Two-penguin GIF preview of a couple scene.
  python3 tools/brainlab/couple_gif.py <tag> <base> [gap_px] [--gap N] [--front him|her|auto] [--frames N] [--metrics]
him = clip '<base>-him' (else '<base>') on the left, her = '<base>-her' (else '<base>') + '-l' twin on the right.
Writes out/couple/<base>.gif and out/couple/<base>-keys.png (8 keys).
  gap_px / --gap   distance between the two window centres in px (default 150 = the real side gap).
  --front          which window is drawn on top: her (default, today's behaviour), him, or auto = per frame the clip's own
                   `ReactionPose.inFront` (1 = this penguin in front, 0 = behind, unset = her on top). brainlab writes <frames>/order.txt.
  --frames N       also write out/couple/dense-<base>.png: N evenly spaced composited frames (6 columns) plus, for every hit-stop
                   (a run of identical frames), the frame before, the first frozen frame and the frame after.
  --metrics        print the scene_metrics.py row (loop pop, dead frames, edge clipping, occlusion, motion) for this scene only.
Always prints the clip names, frame counts and durations. Exits non-zero (with a message) when a clip is missing."""
import argparse, glob, os, re, subprocess, sys
from PIL import Image, ImageChops, ImageDraw

ap = argparse.ArgumentParser(usage="couple_gif.py <tag> <base> [gap_px] [--gap N] [--front him|her|auto] [--frames N] [--metrics]")
ap.add_argument("tag"); ap.add_argument("base"); ap.add_argument("gap_pos", nargs="?", type=int)
ap.add_argument("--gap", type=int); ap.add_argument("--front", choices=["him", "her", "auto"], default="her")
ap.add_argument("--frames", type=int, default=0); ap.add_argument("--metrics", action="store_true")
ap.add_argument("--clips", help="him,her clip names when they do not follow <base>-him / <base>-her")
a = ap.parse_args()
tag, base = a.tag, a.base
gap = a.gap if a.gap is not None else (a.gap_pos if a.gap_pos is not None else 150)
here = os.path.dirname(os.path.abspath(__file__)); os.chdir(here)
if not os.path.exists(f"brainlab-{tag}"):
    r = subprocess.run(["./react.sh", tag], capture_output=True, text=True)
    if not os.path.exists(f"brainlab-{tag}"): sys.exit(f"couple_gif: build failed (brainlab-{tag} missing):\n{r.stdout}{r.stderr}")

def render(clip, who):
    """Frames, per-frame order flags and clip duration of one clip; None when the clip does not exist."""
    d = f"out/couple/_{clip}"
    subprocess.run(["rm", "-rf", d]); os.makedirs(d, exist_ok=True)
    r = subprocess.run([f"./brainlab-{tag}", f"react:{clip}"], env=dict(os.environ, FRAMES_DIR=d, FPS="30", **{who: "1"}), capture_output=True, text=True)
    fs = sorted(glob.glob(f"{d}/f*.png"))
    if r.returncode != 0 or not fs: return None
    od = open(f"{d}/order.txt").read().split() if os.path.exists(f"{d}/order.txt") else []
    dur = float(open(f"{d}/duration.txt").read()) if os.path.exists(f"{d}/duration.txt") else len(fs) / 30
    return fs, od, dur, d

tried = []
def pick(suffix, mirror):
    if a.clips:
        n = a.clips.split(",")[1 if mirror else 0]
        for c in ([n + "-l", n] if mirror else [n]):
            got = render(c, "HER" if mirror else "HIM")
            if got: return got + (c,)
        sys.exit(f"couple_gif: no clip {n}")
    cands = ([f"{base}-{suffix}-l", f"{base}-{suffix}"] if mirror else [f"{base}-{suffix}"]) + ([f"{base}-l", base] if mirror else [base])
    for c in cands:
        got = render(c, "HER" if mirror else "HIM"); tried.append(c)
        if got: return got + (c,)
    sys.exit(f"couple_gif: no clip found for '{base}' ({suffix}); tried: {', '.join(cands)}. Is it registered in CoupleClips.all (or ContactLabClips.all) and was brainlab-{tag} rebuilt (./react.sh {tag})?")
him, ho, hdur, hdir, hn = pick("him", False); her, ro, rdur, rdir, rn = pick("her", True)
print(f"him: {hn}  {len(him)} frames  {hdur:.2f} s | her: {rn}  {len(her)} frames  {rdur:.2f} s  (front={a.front}, gap={gap}px)")
if abs(hdur - rdur) > 0.05: print(f"WARNING: him and her clip durations differ ({hdur:.2f} vs {rdur:.2f} s)")
n = max(len(him), len(her))
A = Image.open(him[0]).convert("RGBA"); w, h = A.size
W = w + gap

def him_on_top(i):
    if a.front == "him": return True
    if a.front == "her": return False
    hf = ho[min(i, len(ho) - 1)] if ho else "-"; rf = ro[min(i, len(ro) - 1)] if ro else "-"
    if hf == "1" or rf == "0": return True
    return False

bgimg = Image.new("RGBA", (W, h)); _d = ImageDraw.Draw(bgimg)
for y in range(h):
    t = y / h; _d.line([(0, y), (W, y)], fill=(int(235 - 25 * t), int(225 - 20 * t), int(240 - 30 * t), 255))
frames = []
for i in range(n):
    A_ = Image.open(him[min(i, len(him) - 1)]).convert("RGBA"); B_ = Image.open(her[min(i, len(her) - 1)]).convert("RGBA")
    bg = bgimg.copy()
    if him_on_top(i): bg.alpha_composite(B_, (gap, 0)); bg.alpha_composite(A_, (0, 0))
    else: bg.alpha_composite(A_, (0, 0)); bg.alpha_composite(B_, (gap, 0))
    frames.append(bg)
os.makedirs("out/couple", exist_ok=True)
pal = [f.convert("P", palette=Image.ADAPTIVE) for f in frames]
pal[0].save(f"out/couple/{base}.gif", save_all=True, append_images=pal[1:], duration=33, loop=0, disposal=2)

def sheet(idx, cols, path, scale=2):
    cw, ch = W // scale, h // scale; rows = (len(idx) + cols - 1) // cols
    sh = Image.new("RGB", (cw * cols, ch * rows), (255, 255, 255)); dr = ImageDraw.Draw(sh)
    for k, i in enumerate(idx):
        sh.paste(frames[i].convert("RGB").resize((cw, ch)), ((k % cols) * cw, (k // cols) * ch))
        dr.text(((k % cols) * cw + 4, (k // cols) * ch + 2), f"{i} ({i / 30:.2f}s)", fill=(60, 60, 60))
    sh.save(path)

sheet([min(n - 1, int(i * (n - 1) / 7)) for i in range(8)], 4, f"out/couple/{base}-keys.png")
if a.frames > 0:
    idx = [min(n - 1, round(i * (n - 1) / max(1, a.frames - 1))) for i in range(a.frames)]
    # hit-stop context: runs of identical composited frames (all channels frozen)
    extra = []
    for i in range(1, n):
        if ImageChops.difference(frames[i].convert("RGB"), frames[i - 1].convert("RGB")).getbbox() is None and (i < 2 or ImageChops.difference(frames[i - 1].convert("RGB"), frames[i - 2].convert("RGB")).getbbox() is not None):
            extra += [j for j in (i - 2, i - 1, min(n - 1, i + 3)) if j >= 0 and j not in idx and j not in extra]
    if extra: print(f"hit-stop (frozen) frames found near {sorted(set(extra))}")
    sheet(idx + sorted(extra), 6, f"out/couple/dense-{base}.png")
    print(f"dense sheet -> out/couple/dense-{base}.png ({len(idx)} + {len(extra)} frames)")
print(f"{n} frames ({n / 30:.2f} s) -> out/couple/{base}.gif")

if a.metrics:
    # scene_metrics.py expects dirs _<scene>-him and _<scene>-her-l; link them when the clips are shared (<base> / <base>-l)
    for src, dst in ((hdir, f"out/couple/_{base}-him"), (rdir, f"out/couple/_{base}-her-l")):
        if os.path.abspath(src) != os.path.abspath(dst):
            if os.path.islink(dst) or os.path.exists(dst): subprocess.run(["rm", "-rf", dst])
            os.symlink(os.path.basename(src), dst)
    code = open("scene_metrics.py").read()
    code = re.sub(r"^scenes=.*$", f"scenes=[{base!r}]", code, flags=re.M)
    exec(compile(code, "scene_metrics.py", "exec"), {"__name__": "__main__", "__file__": os.path.join(here, "scene_metrics.py")})
