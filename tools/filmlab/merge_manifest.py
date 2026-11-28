import json, os, sys, struct, zlib
here = os.path.dirname(os.path.abspath(__file__))
dest = os.path.join(here, "..", "..", "video", "assets", "pengu")
mf = os.path.join(dest, "manifest.json")
existing = None
if os.path.exists(mf):
    existing = json.load(open(mf))
clips = existing["clips"] if isinstance(existing, dict) and "clips" in existing else (existing if isinstance(existing, list) else [])
by = {c["name"]: c for c in clips}
for n in sys.argv[1:]:
    p = os.path.join(here, "out", n + ".json")
    if os.path.exists(p):
        by[n] = json.load(open(p))
order = list(by.values())
out = {"clips": order} if not isinstance(existing, list) else order
json.dump(out, open(mf, "w"), indent=2)
print("manifest:", len(order), "clips")
