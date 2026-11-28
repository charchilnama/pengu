"""Compose Pengu's AppIcon and MenuBarIcon from bench renders.
Usage: python3 -I make_icons.py <threeQuarter.png> <front_mask.png> <repo_root>"""
import sys, json, os
from PIL import Image, ImageDraw, ImageFilter, ImageChops

tq_path, mask_path, root = sys.argv[1:4]
assets = os.path.join(root, "Resources/Assets.xcassets")

def lerp(a, b, t): return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))

# ---------- App icon (1024 master) ----------
S = 1024
body = int(S * 0.8125)           # 832 px squircle area (standard ~10% inset)
off = (S - body) // 2
radius = int(body * 0.224)

# diagonal gradient: cool ice-blue top-left to warm peach bottom-right
c1, c2 = (120, 190, 235), (255, 196, 170)
grad = Image.new("RGB", (body, body))
px = grad.load()
for y in range(body):
    for x in range(body):
        t = (x * 0.35 + y * 0.65) / body
        px[x, y] = lerp(c1, c2, t)
# soft highlight at top
hl = Image.new("L", (body, body), 0)
ImageDraw.Draw(hl).ellipse((-body * 0.2, -body * 0.9, body * 1.2, body * 0.45), fill=70)
hl = hl.filter(ImageFilter.GaussianBlur(60))
grad = Image.composite(Image.new("RGB", (body, body), (255, 255, 255)), grad, hl)

sq = Image.new("L", (body * 4, body * 4), 0)
ImageDraw.Draw(sq).rounded_rectangle((0, 0, body * 4 - 1, body * 4 - 1), radius * 4, fill=255)
sq = sq.resize((body, body), Image.LANCZOS)

canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))
# drop shadow of the tile
sh = Image.new("L", (S, S), 0)
sh.paste(sq, (off, off + 10))
sh = sh.filter(ImageFilter.GaussianBlur(14)).point(lambda v: int(v * 0.35))
canvas.paste(Image.new("RGBA", (S, S), (20, 30, 60, 255)), (0, 0), sh)
tile = grad.convert("RGBA"); tile.putalpha(sq)
canvas.alpha_composite(tile, (off, off))

# penguin
tq = Image.open(tq_path).convert("RGBA")
tq = tq.crop(tq.getchannel("A").getbbox())
target_h = int(body * 0.74)
scale = target_h / tq.height
if tq.width * scale > body * 0.8: scale = body * 0.8 / tq.width
tq = tq.resize((int(tq.width * scale), int(tq.height * scale)), Image.LANCZOS)
px_ = (S - tq.width) // 2
py_ = off + body - tq.height - int(body * 0.09)
# soft ground shadow + body shadow
layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
ell = Image.new("L", (S, S), 0)
ImageDraw.Draw(ell).ellipse((px_ + tq.width * 0.12, py_ + tq.height - 38, px_ + tq.width * 0.88, py_ + tq.height + 22), fill=110)
ell = ell.filter(ImageFilter.GaussianBlur(16))
layer.paste(Image.new("RGBA", (S, S), (30, 40, 80, 255)), (0, 0), ell)
a = Image.new("L", (S, S), 0); a.paste(tq.getchannel("A"), (px_ + 6, py_ + 14))
a = a.filter(ImageFilter.GaussianBlur(14)).point(lambda v: int(v * 0.30))
layer.paste(Image.new("RGBA", (S, S), (30, 40, 80, 255)), (0, 0), a)
canvas.alpha_composite(layer)
canvas.alpha_composite(tq, (px_, py_))
canvas.save("/tmp/_unused.png") if False else None

setdir = os.path.join(assets, "AppIcon.appiconset")
os.makedirs(setdir, exist_ok=True)
images = []
for pt in (16, 32, 128, 256, 512):
    for sc in (1, 2):
        px_size = pt * sc
        name = f"icon_{pt}x{pt}@{sc}x.png"
        canvas.resize((px_size, px_size), Image.LANCZOS).save(os.path.join(setdir, name))
        images.append({"filename": name, "idiom": "mac", "scale": f"{sc}x", "size": f"{pt}x{pt}"})
canvas.save(os.path.join(setdir, "icon_master_1024.png"))
json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, open(os.path.join(setdir, "Contents.json"), "w"), indent=2)
# 64px variant for convenience (not referenced by Contents.json)
canvas.resize((64, 64), Image.LANCZOS).save(os.path.join(setdir, "icon_64.png"))

# ---------- Menu bar template icon ----------
m = Image.open(mask_path).convert("RGBA")
alpha = m.getchannel("A")
alpha = alpha.crop(alpha.getbbox())
side = max(alpha.size)
sq_a = Image.new("L", (side, side), 0)
sq_a.paste(alpha, ((side - alpha.width) // 2, (side - alpha.height) // 2))
big = 720
sq_a = sq_a.resize((big, big), Image.LANCZOS)
# simplify: threshold, round off small bumps
sq_a = sq_a.point(lambda v: 255 if v > 128 else 0).filter(ImageFilter.GaussianBlur(5)).point(lambda v: 255 if v > 128 else 0)
# cut out belly oval and eyes so it reads as a penguin
cut = ImageDraw.Draw(sq_a)
cut.ellipse((big * 0.30, big * 0.50, big * 0.70, big * 0.88), fill=0)       # belly
sq_a2 = sq_a
# re-add a thin inner outline of the belly by drawing the black eyes back as holes in head
cut.ellipse((big * 0.36, big * 0.30, big * 0.44, big * 0.38), fill=0)
cut.ellipse((big * 0.56, big * 0.30, big * 0.64, big * 0.38), fill=0)
# beak
cut.polygon([(big*0.45, big*0.42), (big*0.55, big*0.42), (big*0.5, big*0.48)], fill=0)
mdir = os.path.join(assets, "MenuBarIcon.imageset")
os.makedirs(mdir, exist_ok=True)
files = []
for sc in (1, 2):
    px_size = 18 * sc
    inner = px_size - 2 * sc   # 1pt padding
    ic = sq_a.resize((inner, inner), Image.LANCZOS)
    out = Image.new("LA", (px_size, px_size), (0, 0))
    black = Image.new("L", (inner, inner), 0)
    out.paste(Image.merge("LA", (black, ic)), (sc, sc))
    name = f"menubar@{sc}x.png"
    out.convert("RGBA").save(os.path.join(mdir, name))
    files.append({"filename": name, "idiom": "universal", "scale": f"{sc}x"})
json.dump({"images": files, "info": {"author": "xcode", "version": 1},
           "properties": {"template-rendering-intent": "template"}}, open(os.path.join(mdir, "Contents.json"), "w"), indent=2)
