#!/usr/bin/env python3
"""Scene QA metrics: python3 tools/brainlab/scene_metrics.py
Per scene: duration, loop pop (first vs last frame), dead-frame share, window-edge clipping, how much of HIM is covered by HER at the real gap (150 px), motion energy. Uses the _<clip> frame dirs that couple_gif.py leaves in out/couple."""
import glob, os
from PIL import Image, ImageChops
base=os.path.join(os.path.dirname(os.path.abspath(__file__)),"out","couple"); GAP=150
def mask(f):
    a=Image.open(f).getchannel("A").point(lambda v:255 if v>40 else 0); return a
def load(d): return [mask(f) for f in sorted(glob.glob(f"{base}/{d}/f*.png"))]
def frac(m): h=m.histogram(); return h[255]/ (m.width*m.height)
def diff(a,b): return frac(ImageChops.difference(a,b))
def edge(m):
    w,h=m.size
    return any(m.crop(box).getbbox() for box in [(0,0,2,h),(w-2,0,w,h),(0,0,w,2),(0,h-2,w,h)])
scenes=sorted({os.path.basename(p)[1:].rsplit("-him",1)[0] for p in glob.glob(f"{base}/_dudu-*-him")})
print(f"{'scene':22}{'sec':>5}{'loopH%':>7}{'loopB%':>7}{'deadH%':>7}{'deadB%':>7}{'edge':>5}{'occMax%':>8}{'occAvg%':>8}{'motH%':>6}{'motB%':>6}")
for s in scenes:
    h=load(f"_{s}-him"); b=load(f"_{s}-her-l"); n=min(len(h),len(b)); h,b=h[:n],b[:n]
    lh=100*diff(h[0],h[-1]); lb=100*diff(b[0],b[-1])
    dH=[diff(h[i],h[i+1]) for i in range(n-1)]; dB=[diff(b[i],b[i+1]) for i in range(n-1)]
    deadH=100*sum(x<0.0004 for x in dH)/len(dH); deadB=100*sum(x<0.0004 for x in dB)/len(dB)
    ec=sum(edge(m) for m in h)+sum(edge(m) for m in b)
    occ=[]
    for i in range(0,n,2):
        H=Image.new("L",(400+GAP,480),0); B=Image.new("L",(400+GAP,480),0); H.paste(h[i],(0,0)); B.paste(b[i],(GAP,0))
        inter=ImageChops.multiply(H,B); tot=H.histogram()[255]
        occ.append(100*inter.histogram()[255]/tot if tot else 0)
    print(f"{s:22}{n/30:5.1f}{lh:7.2f}{lb:7.2f}{deadH:7.0f}{deadB:7.0f}{ec:5d}{max(occ):8.0f}{sum(occ)/len(occ):8.0f}{100*sum(dH)/len(dH):6.2f}{100*sum(dB)/len(dB):6.2f}")
