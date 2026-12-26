#!/usr/bin/env python3
"""chunk.py IMAGE OUTDIR: cut an image into 256 MiB pieces, gzip each, record both hashes."""
import gzip, hashlib, json, os, sys
from concurrent.futures import ProcessPoolExecutor
C = 256 << 20
def one(a):
    p, o, i = a
    with open(p, "rb") as f: f.seek(i * C); b = f.read(C)
    b += bytes(C - len(b)); z = gzip.compress(b, 1 if len(sys.argv) < 4 else int(sys.argv[3]), mtime=0); n = f"rootfs.{i:03d}.gz"; open(os.path.join(o, n), "wb").write(z)
    return {"file": n, "sha256": hashlib.sha256(b).hexdigest(), "gz_sha256": hashlib.sha256(z).hexdigest()}
if __name__ == "__main__":
    p, o = sys.argv[1:3]; os.makedirs(o, exist_ok=True); k = -(-os.path.getsize(p) // C)
    with ProcessPoolExecutor(3) as ex: r = list(ex.map(one, [(p, o, i) for i in range(k)]))
    json.dump({"image": hashlib.sha256("".join(x["sha256"] for x in r).encode()).hexdigest(), "size": os.path.getsize(p), "chunks": r}, open(os.path.join(o, "chunks.json"), "w"), indent=1); print(k, "pieces", sum(os.path.getsize(os.path.join(o, x["file"])) for x in r) >> 20, "MiB")
