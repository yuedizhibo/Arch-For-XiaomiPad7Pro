#!/usr/bin/env python3
"""rechunk.py IMAGE OUTDIR: refresh only the pieces that changed since the last chunk.py run, and check every other piece's image data."""
import gzip, hashlib, json, os, sys
from concurrent.futures import ThreadPoolExecutor
C = 256 << 20
def main():
    p, o = sys.argv[1:3]; f = os.path.join(o, "chunks.json"); m = json.load(open(f)); assert os.path.getsize(p) == m["size"]
    def one(i):
        with open(p, "rb") as h: h.seek(i * C); b = h.read(C)
        b += bytes(C - len(b)); s = hashlib.sha256(b).hexdigest(); c = m["chunks"][i]
        if s == c["sha256"]: return i, None
        z = gzip.compress(b, 1, mtime=0); t = os.path.join(o, c["file"]); open(t + ".new", "wb").write(z); os.replace(t + ".new", t)
        return i, {"file": c["file"], "sha256": s, "gz_sha256": hashlib.sha256(z).hexdigest()}
    with ThreadPoolExecutor(4) as ex: r = list(ex.map(one, range(len(m["chunks"]))))
    ch = [i for i, x in r if x]
    for i, x in r:
        if x: m["chunks"][i] = x
    m["image"] = hashlib.sha256("".join(x["sha256"] for x in m["chunks"]).encode()).hexdigest(); json.dump(m, open(f, "w"), indent=1); print("pieces checked:", len(r), "refreshed:", ch)
    def gz(c): return hashlib.sha256(open(os.path.join(o, c["file"]), "rb").read()).hexdigest() == c["gz_sha256"]
    with ThreadPoolExecutor(4) as ex: print("compressed files damaged:", [c["file"] for c, ok in zip(m["chunks"], ex.map(gz, m["chunks"])) if not ok] or "none")
main()
