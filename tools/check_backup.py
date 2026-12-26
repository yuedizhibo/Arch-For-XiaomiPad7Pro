#!/usr/bin/env python3
"""check_backup.py DIR: files on the PC against the manifest, and A/B partitions against hashes computed on the tablet. Read-only."""
import concurrent.futures as F, hashlib, json, os, sys, urllib.request
d = sys.argv[1]; m = json.load(open(os.path.join(d, "manifest.json"))); op = urllib.request.build_opener(urllib.request.ProxyHandler({}))
def h(n):
    with open(os.path.join(d, n + ".img"), "rb") as f: return n, hashlib.file_digest(f, "sha256").hexdigest() == m[n]["sha256"] and os.path.getsize(f.name) == m[n]["size"]
with F.ThreadPoolExecutor(6) as p: bad = [n for n, ok in p.map(h, m) if not ok]
print(f"{len(m)} files, {sum(x['size'] for x in m.values())/1e9:.2f} GB, damaged: {bad or 'none'}")
t = op.open("http://172.16.42.1/cgi-bin/do?pairs", timeout=110).read().decode().split("\n"); n = b = 0
for l in t:
    x = l.split()
    if len(x) == 6:
        for s, v in (("_b", x[4]), ("_a", x[5])): n += 1; b += m[x[0] + s]["sha256"] != v
print(f"compared with the tablet itself: {n} partitions, different: {b}")
