#!/usr/bin/env python3
"""PC side of the installer. Python 3 standard library only.

  pad.py info                     read-only: slots, partitions
  pad.py backup DIR               read-only: save every partition except userdata/super, with SHA-256
  pad.py compare                  read-only: is slot A firmware identical to slot B?
  pad.py plan GiB                 read-only: show the partition layout that "split" would create
  pad.py split GiB DIR            ERASES ANDROID DATA. Needs a complete backup in DIR
  pad.py undo DIR                 remove the linux partition again: put back the table saved by split
  pad.py rootfs FOLDER            write the prepared Linux image (resumable, every piece verified)
  pad.py sync                     copy running firmware to the inactive slot, verified
  pad.py linuxboot FILE           write the Linux boot image to the inactive slot
  pad.py activate                 make the Linux slot active (all checks are repeated first)
  pad.py android | reboot         go back to HyperOS / restart
"""
import argparse, hashlib, json, os, struct, sys, time, urllib.request
BASE = os.environ.get("PAD_URL", "http://172.16.42.1")
op = urllib.request.build_opener(urllib.request.ProxyHandler({}))   # never through a proxy
def get(path, data=None, timeout=900):
    return op.open(urllib.request.Request(BASE + path, data=data, method="POST" if data is not None else "GET"), timeout=timeout)
def do(q, data=None, timeout=900):
    t = get("/cgi-bin/do?" + q, data, timeout).read().decode("utf-8", "replace").strip()
    if t.splitlines()[-1:] != ["OK"]: sys.exit(f"失败 / failed: {q}\n{t}")
    return t
def parts(): return [(a, b, int(c)) for a, b, c in (l.split() for l in get("/partitions.txt").read().decode().splitlines())]
SKIP = {"userdata", "super", "linux"}
def backup(d):
    os.makedirs(d, exist_ok=True); man = {}; ps = [p for p in parts() if p[0] not in SKIP]; names = [p[0] for p in ps]
    if len(set(names)) != len(names): print("note: duplicate names are saved once per name:", sorted({n for n in names if names.count(n) > 1}))
    for i, (n, dev, size) in enumerate(dict((p[0], p) for p in ps).values()):
        f = os.path.join(d, n + ".img"); h = hashlib.sha256(); got = 0
        with get("/cgi-bin/part?" + n) as r, open(f + ".tmp", "wb") as o:
            while b := r.read(1 << 20): o.write(b); h.update(b); got += len(b)
        if got != size: sys.exit(f"{n}: got {got} of {size} bytes")
        os.replace(f + ".tmp", f); man[n] = {"size": size, "sha256": h.hexdigest()}; print(f"\r{i+1}/{len(ps)} {n:<24}", end="", flush=True)
    for x in ("slot.txt", "partitions.txt", "dmesg.txt") + tuple(f"gpt_sd{c}.bin" for c in "abcdefgh"):
        try: open(os.path.join(d, x), "wb").write(get("/" + x).read())
        except OSError: pass
    json.dump(man, open(os.path.join(d, "manifest.json"), "w"), indent=1); print(f"\nbackup complete: {len(man)} partitions")
def check_backup(d):
    man = json.load(open(os.path.join(d, "manifest.json"))); need = {n for n, _, _ in parts()} - SKIP
    if need - set(man): sys.exit(f"backup lacks {sorted(need - set(man))}")
    for n, m in man.items():
        with open(os.path.join(d, n + ".img"), "rb") as f:
            if hashlib.file_digest(f, "sha256").hexdigest() != m["sha256"]: sys.exit(f"backup of {n} is damaged")
def rootfs(d):
    man = json.load(open(os.path.join(d, "chunks.json"))); st = os.path.join(d, "sent.json"); part = [p for p in parts() if p[0] == "linux"]
    if not part: sys.exit("no linux partition yet")
    guid = hashlib.sha256(get(f"/gpt_{part[0][1].rstrip('0123456789')}.bin").read()).hexdigest()
    sent = json.load(open(st)) if os.path.exists(st) else {}
    done = set(sent.get("done", [])) if sent.get("disk") == guid and sent.get("image") == man["image"] else set()
    for i, c in enumerate(man["chunks"]):
        if i in done: continue
        b = open(os.path.join(d, c["file"]), "rb").read()
        if hashlib.sha256(b).hexdigest() != c["gz_sha256"]: sys.exit(f"{c['file']} is damaged on the PC")
        for k in range(3):
            try: do(f"chunk&{i}&{c['sha256']}", b); break
            except (OSError, SystemExit) as e:
                if k == 2: raise
                print(f"\nretry {i}: {e}"); time.sleep(3)
        done.add(i); json.dump({"disk": guid, "image": man["image"], "done": sorted(done)}, open(st, "w")); print(f"\r{len(done)}/{len(man['chunks'])}", end="", flush=True)
    print("\nroot filesystem written and verified")
def avb_check(d):
    """What the bootloader insists on even when unlocked: a footer in the last 64 bytes that points to intact verification data."""
    f = d[-64:]
    if f[:4] != b"AVBf": return None
    o, at, n = struct.unpack_from(">QQQ", f, 12); v = d[at:at + n]
    if at < o or at + n > len(d) - 64 or v[:4] != b"AVB0": return None
    au, ax, alg, ho, hn = struct.unpack_from(">QQIQQ", v, 12)
    if 256 + au + ax > n or (alg and hashlib.sha256(v[:256] + v[256 + au:256 + au + ax]).digest() != v[256 + ho:256 + ho + hn]): return None
    return o, at, v
def avb_wrap(img, stock):
    """Boot image as it must be on the partition. Android's verification data sits right behind Android's smaller image and would be
    overwritten, while the footer at the end of the partition still points there: the bootloader then rejects the whole slot (seen
    2026-12-26). Move it behind the new image, as Magisk does. Unlocked, a different image is accepted; damaged data is not."""
    r = avb_check(stock)
    if not r: sys.exit("the running boot partition has no valid verification data, nothing written")
    v = r[2]; at = len(img) + 4095 & ~4095
    if at + len(v) > len(stock) - 4096: sys.exit("boot image too large for the partition")
    out = bytearray(len(stock)); out[:len(img)] = img; out[at:at + len(v)] = v; f = bytearray(stock[-64:]); struct.pack_into(">QQQ", f, 12, len(img), at, len(v)); out[-64:] = f
    q = avb_check(bytes(out)); assert q == (len(img), at, v) and out[:len(img)] == img
    return bytes(out)
def main():
    a = sys.argv[1:]; c = a[0] if a else ""; n = {"backup": 1, "plan": 1, "split": 2, "undo": 1, "rootfs": 1, "linuxboot": 1}.get(c, 0)
    if c not in ("info", "backup", "compare", "plan", "split", "undo", "rootfs", "sync", "linuxboot", "activate", "android", "reboot") or len(a) != n + 1: sys.exit(__doc__)
    if c == "info": print(get("/slots.txt").read().decode(), get("/slot.txt").read().decode(), *(f"{p[0]:<24}{p[1]:<8}{p[2]}" for p in parts()), sep="\n")
    elif c == "backup": backup(a[1])
    elif c == "compare": print("\n".join(" ".join(l.split()[:4]) for l in do("pairs").splitlines()))
    elif c == "plan": print(do(f"plan&{int(a[1])}"))
    elif c == "split":
        check_backup(a[2]); print(do(f"plan&{int(a[1])}"))
        if input("这会清空 HyperOS 的全部用户数据。输入 ERASE 继续: ") != "ERASE": sys.exit("cancelled")
        print(do(f"split&{int(a[1])}&ERASE-ANDROID-DATA")); open(os.path.join(a[2], "gpt-old.bin"), "wb").write(get("/gpt-old.bin").read())
    elif c == "undo":
        b = open(os.path.join(a[1], "gpt-old.bin"), "rb").read()
        if input("这会删除 linux 分区和里面的全部内容。输入 REMOVE 继续: ") != "REMOVE": sys.exit("cancelled")
        print(do("undo", b))
    elif c == "rootfs": rootfs(a[1])
    elif c == "linuxboot":
        android = dict(x.split("=") for x in get("/slots.txt").read().decode().split())["android"]
        b = avb_wrap(open(a[1], "rb").read(), get("/cgi-bin/part?boot_" + android).read()); print("verification data moved behind the new image"); print(do("linuxboot&" + hashlib.sha256(b).hexdigest(), b))
    else: print(do(c))
if __name__ == "__main__": main()
