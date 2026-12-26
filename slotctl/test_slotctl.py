#!/usr/bin/env python3
"""Exercise slotctl on synthetic 4K-sector GPT images. Never touches real disks."""
import os, struct, subprocess, sys, tempfile, uuid, zlib
B, S = os.path.abspath(sys.argv[1]), 4096
INA = uuid.UUID("77036CD4-03D5-42BB-8ED1-37E5A88BAA34").bytes_le
crc = lambda b: zlib.crc32(b) & 0xffffffff
def mk(path, parts, n=64, lbas=2048):
    e = bytearray(n*128); lba = 64
    for i,(nm,ty,fl) in enumerate(parts):
        struct.pack_into("<16s16sQQQ72s", e, i*128, ty, uuid.uuid4().bytes_le, lba, lba+7, fl, nm.encode("utf-16le")); lba += 8
    es = len(e)//S; last = lbas-2-es
    def h(cur, alt, pl):
        b = bytearray(S); struct.pack_into("<8sIIIIQQQQ16sQIII", b, 0, b"EFI PART", 0x10000, 92, 0, 0, cur, alt, 6, last, b"D"*16, pl, n, 128, crc(e))
        struct.pack_into("<I", b, 16, crc(b[:92])); return b
    img = bytearray(lbas*S); img[S:2*S] = h(1, lbas-1, 2); img[2*S:2*S+len(e)] = e
    img[(last+1)*S:(last+1)*S+len(e)] = e; img[(lbas-1)*S:] = h(lbas-1, 1, last+1)
    open(path, "wb").write(img)
def ents(path):
    d = open(path,"rb").read(); r = []
    for h in (d[S:2*S], d[-S:]):
        pl, n = struct.unpack_from("<QI", h, 72); e = d[pl*S:pl*S+n*128]
        t = bytearray(h[:92]); t[16:20] = b"\0"*4
        assert crc(t) == struct.unpack_from("<I", h, 16)[0] and crc(e) == struct.unpack_from("<I", h, 88)[0], "bad CRC"
        r.append(e)
    assert r[0] == r[1], "primary/backup differ"
    return {e[56:128].decode("utf-16le").rstrip("\0"): (e[:16], struct.unpack_from("<Q", e, 48)[0]) for e in (r[0][i:i+128] for i in range(0, len(r[0]), 128)) if any(e[:16])}
OWN = ["uefi","cpucp_dtb","pvmfw"]; G = {k:(uuid.uuid4().bytes_le, uuid.uuid4().bytes_le) for k in OWN}	# (active GUID, idle GUID)
def good(e, t):	# e: entries, t: "a"/"b" active
    o = "ab".replace(t,""); two = [k[:-2] for k in e if k.endswith("_a")]
    return all((e[p+"_"+t][0]==G[p][0] and e[p+"_"+o][0]==G[p][1]) if p in OWN else p=="init_boot" or (e[p+"_"+o][0]==INA and e[p+"_"+t][0]!=INA) for p in two) \
        and all(e[p+"_"+t][1]>>50&1==1 and e[p+"_"+t][1]>>55&1==0 and e[p+"_"+o][1]>>50&1==0 for p in two)
def setup(d):
    names = ["boot","xbl_cfg","abl","tz","dtbo","vendor_boot"]; p = []
    # mirrors the tablet: B active+successful, A unbootable
    for nm in names:
        ty = uuid.uuid4().bytes_le
        p.append((nm+"_a", INA, (1<<55|1<<54|7<<51) if nm=="boot" else 0)); p.append((nm+"_b", ty, (3<<48|1<<50|6<<51|1<<54) if nm=="boot" else 0))
    act, idle = (3<<48|1<<50|7<<51|1<<54), (3<<48|7<<51|1<<54|1<<55)
    p = [(k,t,f or (act if k.endswith("_b") else idle)) for k,t,f in p]
    for nm in OWN: p += [(nm+"_a", G[nm][1], idle), (nm+"_b", G[nm][0], act)]
    same = uuid.uuid4().bytes_le; p += [("init_boot_a", same, idle), ("init_boot_b", same, act)]
    mk(d+"/l4", p)
    g = uuid.uuid4().bytes_le
    mk(d+"/l0", [("userdata",g,0),("countrycode_a",g,0),("countrycode_b",g,1<<50),("vbmeta_system_a",g,0),("vbmeta_system_b",g,1<<50)])
    open(d+"/bsg","w").write("2\n")
def run(d, *a, **env):
    return subprocess.run([B,*a], env={"SLOTCTL_LUN4":d+"/l4","SLOTCTL_LUN0":d+"/l0","SLOTCTL_FAKE_BSG":d+"/bsg",**env}, capture_output=True, text=True)
rd = lambda d: tuple(open(d+"/"+f,"rb").read() for f in ("l4","l0","bsg"))
n = 0
def ok(c, m):
    global n; n += 1; print(("ok   " if c else "FAIL ")+m); c or sys.exit(1)
with tempfile.TemporaryDirectory() as d:
    setup(d); o = rd(d)
    r = run(d,"show"); ok(r.returncode==0 and rd(d)==o and "unbootable=1" in r.stdout, "show is read-only and reports state")
    r = run(d,"set","a"); ok(r.returncode==0 and rd(d)==o and "to_swap=10" in r.stdout, "set without --commit writes nothing")
    for a in (["a"],["set","c","--commit"],["set","a","--force"],["show","x"],[]): ok(run(d,*a).returncode==2 and rd(d)==o, f"rejects {a}")
    r = run(d,"set","a","--commit"); e4, e0 = ents(d+"/l4"), ents(d+"/l0")
    ok(r.returncode==0 and open(d+"/bsg").read()=="1\n", "commit to A")
    ok(good(e4,"a"), "every pair moved to A: type GUIDs and active bits, also uefi/cpucp_dtb/pvmfw")
    ok(e4["boot_a"][1]>>48 == 0x7f and not e4["boot_a"][1]>>55&1, "A active/successful, unbootable cleared")
    ok(e0["vbmeta_system_a"][1]>>50&1==1 and e0["vbmeta_system_b"][1]>>50&1==0, "LUN0 active bits moved")
    s = rd(d); r = run(d,"set","a","--commit"); ok(r.returncode==0 and rd(d)==s, "repeat is idempotent")
    run(d,"set","b","--commit"); e = ents(d+"/l4"); ok(good(e,"b") and open(d+"/bsg").read()=="2\n", "round trip to B")
    for bad in ((0,0),(1,1)):	# neither or both sides of uefi marked active: must refuse
        setup(d); b = bytearray(open(d+"/l4","rb").read())
        q = {e[56:128].decode("utf-16le").rstrip("\0"):i for i,e in ((i,b[2*S+i*128:2*S+i*128+128]) for i in range(64))}
        for base in (2*S, len(b)-S-64*128):
            for side,v in zip("ab",bad):
                o4 = base+q["uefi_"+side]*128+48; f = struct.unpack_from("<Q",b,o4)[0]&~(1<<50); struct.pack_into("<Q",b,o4,f|v<<50)
        for hp,e0_ in ((S,2*S),(len(b)-S,len(b)-S-64*128)):
            struct.pack_into("<I",b,hp+88,crc(b[e0_:e0_+64*128])); struct.pack_into("<I",b,hp+16,0); struct.pack_into("<I",b,hp+16,crc(b[hp:hp+92]))
        open(d+"/l4","wb").write(b); o = rd(d); r = run(d,"set","a","--commit"); ok(r.returncode==1 and "uefi" in r.stderr and rd(d)==o, f"unclear uefi pair {bad}: nothing written")
    setup(d); o = rd(d); r = run(d,"set","a","--commit",SLOTCTL_FAKE_BSG=d+"/none"); ok(r.returncode==1 and rd(d)==o, "no UFS access: nothing written")
    os.chmod(d+"/bsg",0o444); r = run(d,"set","a","--commit"); os.chmod(d+"/bsg",0o644)
    ok(r.returncode==3 and rd(d)==o, "boot-LUN write failure: both GPTs rolled back byte-for-byte")
    for f,off,m in (("l4",2*S+5,"primary"),("l4",-S-10,"backup"),("l0",2*S+5,"LUN0 primary")):
        setup(d); b = bytearray(open(f"{d}/{f}","rb").read()); b[off] ^= 1; open(f"{d}/{f}","wb").write(b); o = rd(d)
        r = run(d,"set","a","--commit"); ok(r.returncode==1 and rd(d)==o, f"corrupt {m} table: nothing written")
print(n, "checks passed")
