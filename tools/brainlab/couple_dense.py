#!/usr/bin/env python3
"""24-frame contact sheet per scene: python3 tools/brainlab/couple_dense.py <base> [<base> ...] -> out/couple/dense-<base>.png"""
import sys
from PIL import Image
import os
base=os.path.join(os.path.dirname(os.path.abspath(__file__)),"out","couple")
for name in sys.argv[1:]:
    im=Image.open(f"{base}/{name}.gif"); n=im.n_frames
    idx=[int(i*(n-1)/23) for i in range(24)]
    w,h=im.size; cw,ch=w//3,h//3
    sh=Image.new("RGB",(cw*6,ch*4),"white")
    for k,i in enumerate(idx):
        im.seek(i); f=im.convert("RGB").resize((cw,ch)); sh.paste(f,((k%6)*cw,(k//6)*ch))
    sh.save(f"{base}/dense-{name}.png"); print(name,n,"frames",im.size)
