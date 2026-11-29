#!/bin/bash
# Compiles tools/specexport, runs it twice into temp dirs (never windows/spec) and checks: byte-identical output,
# every ReactionCatalog clip present, no NaN/inf, valid JSON, no absolute local paths, TEST ONLY key marking.
# Usage: Tests/test-specexport.sh [output-dir]   (default: a fresh temp dir, removed at the end)
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
if [ $# -ge 1 ]; then BASE="$1"; mkdir -p "$BASE"; KEEP=1; else BASE="$(mktemp -d "${TMPDIR:-/tmp}/specexport-test.XXXXXX")"; KEEP=0; fi
[ "$KEEP" = 1 ] || trap 'rm -rf "$BASE"' EXIT
case "$(cd "$BASE" && pwd -P)" in "$ROOT/windows/spec"*) echo "FAIL: refusing to write into windows/spec"; exit 1;; esac

BIN="$BASE/specexport-bin"
( cd tools/specexport && ./build.sh >/dev/null && mv specexport "$BIN" )
"$BIN" "$BASE/run1" >/dev/null
"$BIN" "$BASE/run2" >/dev/null
diff -r "$BASE/run1" "$BASE/run2" >/dev/null || { echo "FAIL: two runs differ"; exit 1; }
echo "ok: two runs are byte-identical"

python3 -I - "$BASE/run1" "$ROOT" <<'PY'
import json, os, re, sys
base, root = sys.argv[1], sys.argv[2]
names = []
for d, _, fs in os.walk(base):
    for f in fs:
        names.append(os.path.join(d, f))
assert len(names) >= 10, "expected at least 10 files, got %d" % len(names)
def bad(x):
    raise ValueError("non-finite constant " + x)
docs = {}
for p in sorted(names):
    raw = open(p, encoding="utf-8").read()
    rel = os.path.relpath(p, base)
    docs[rel] = json.loads(raw, parse_constant=bad)          # parses, and rejects NaN/Infinity tokens
    assert "/Users/" not in raw and root not in raw and "/home/" not in raw, rel + ": absolute path"
    assert docs[rel]["schemaVersion"] == 1, rel
    assert rel == "params.json" or docs[rel]["generatedFrom"], rel
def walk(x, where):
    if isinstance(x, float):
        assert x == x and abs(x) != float("inf"), where
    elif isinstance(x, dict):
        for k, v in x.items(): walk(v, where + "/" + k)
    elif isinstance(x, list):
        for v in x: walk(v, where)
for rel, d in docs.items(): walk(d, rel)
print("ok: %d files parse as JSON, finite, no absolute paths" % len(docs))

# Every clip of ReactionCatalog.all (read from the Swift source, in order) is exported with the right sample count.
src = open(os.path.join(root, "Sources/Pengu/Brain/Reactions/ReactionCatalog.swift")).read()
types = re.findall(r'^\s+(\w+Reaction)\.self,', src, re.M)
assert len(types) >= 12, types
names_in_src = []
for t in types:
    s = None
    for f in os.listdir(os.path.join(root, "Sources/Pengu/Brain/Reactions")):
        txt = open(os.path.join(root, "Sources/Pengu/Brain/Reactions", f)).read()
        m = re.search(r'enum\s+' + t + r'\b.*?static let name\s*=\s*"([^"]+)"', txt, re.S)
        if m: s = m.group(1); break
    assert s, "no name for " + t
    names_in_src.append(s)
clips = docs["golden/reaction_clips.json"]["clips"]
assert [c["name"] for c in clips] == names_in_src, ([c["name"] for c in clips], names_in_src)
for c in clips:
    assert len(c["rows"]) == c["sampleCount"] == len(c["sprites"]) >= 60, c["name"]
    assert c["rows"][-1][0] == c["duration"], c["name"]
    assert all(len(r) == len(docs["golden/reaction_clips.json"]["channels"]) for r in c["rows"]), c["name"]
players = {c["clip"] for c in docs["golden/reaction_player.json"]["cases"]}
assert players == set(names_in_src), players
print("ok: all %d clips of ReactionCatalog exported (%s)" % (len(clips), ", ".join(names_in_src)))

assert len(docs["golden/pet_flight.json"]["flights"]) == 200
assert docs["golden/pet_flight.json"]["flights"][0]["events"] is not None
k = docs["golden/update.json"]["testOnlyKey"]
assert "TEST ONLY" in k["WARNING"]
assert any(m["name"] == "valid" and m["parse"] == "ok" and m["verifySignatureTestKey"] == "ok" for m in docs["golden/update.json"]["manifests"])
assert any(m["name"] == "tampered_version_signature_mismatch" and m["verifySignatureTestKey"] != "ok" for m in docs["golden/update.json"]["manifests"])
assert docs["params.json"]["petFlightTuning"]["gravity"]["value"] == 1000
print("ok: spot checks (200 flights, test-only key marked, signature accept/reject)")
PY
echo "specexport tests PASS"
