#!/usr/bin/env python3
"""splitdata on sparse images shaped like the tablet's LUN 0. usage: test_splitdata.py BINARY"""
import os, struct, subprocess, sys, tempfile, uuid, zlib
B, S, G = os.path.abspath(sys.argv[1]), 4096, 1<<30
crc = lambda b: zlib.crc32(b) & 0xffffffff
def mk(p, n=32, used=32, size=480*G, after=False, gap=True):
    L = size//S; first = 6 if gap else 2+n//32; bp = L-1-(4 if gap else n//32); last = bp-1; e = bytearray(n*128); lba = 256
    for i in range(used):
        ud = i == used-1; nm = "userdata" if ud else f"part{i}"
        if after and i == used-2: a,b = last-300,last
        elif ud: a,b = lba,(last-301 if after else last)
        else: a,b = lba,lba+255; lba += 256
        struct.pack_into("<16s16sQQQ72s", e, i*128, uuid.uuid4().bytes_le, uuid.uuid4().bytes_le, a, b, i<<50, nm.encode("utf-16le"))
    def h(c,al,pl):
        b = bytearray(S); struct.pack_into("<8sIIIIQQQQ16sQIII", b, 0, b"EFI PART",0x10000,92,0,0,c,al,first,last,b"D"*16,pl,n,128,crc(e)); struct.pack_into("<I",b,16,crc(b[:92])); return b
    with open(p,"wb") as f:
        f.truncate(size); f.seek(S); f.write(h(1,L-1,2)); f.write(e); f.seek(bp*S); f.write(e); f.seek((L-1)*S); f.write(h(L-1,1,bp))
        a,b = struct.unpack_from("<QQ", e, (used-1)*128+32); f.seek(a*S); f.write(b"\xf2"*(8<<20)); f.seek(b*S); f.write(b"\xee"*S)
def parse(p):
    with open(p,"rb") as f:
        L = os.path.getsize(p)//S; r = []
        for c in (1,L-1):
            f.seek(c*S); h = f.read(S); pl,n = struct.unpack_from("<QI",h,72); f.seek(pl*S); e = f.read(n*128); t = bytearray(h[:92]); t[16:20]=b"\0"*4
            assert crc(t)==struct.unpack_from("<I",h,16)[0] and crc(e)==struct.unpack_from("<I",h,88)[0], "CRC"; r.append((n,e,h))
        assert r[0][1]==r[1][1]
        return r[0][0], {e[56:].decode("utf-16le").rstrip("\0"):(e[:16],*struct.unpack_from("<QQQ",e,32)) for e in (r[0][1][i:i+128] for i in range(0,len(r[0][1]),128)) if any(e[:16])}
def tables(p):
    with open(p,"rb") as f: a = f.read(6*S); f.seek(-6*S,2); return a+f.read()
def run(p,*a): return subprocess.run([B,*map(str,a)],env={"SLOTCTL_LUN0":p},capture_output=True,text=True)
def ok(c,m,r=None):
    print(("ok   " if c else "FAIL ")+m, "" if c or not r else (r.returncode,r.stdout,r.stderr)); c or sys.exit(1)
with tempfile.TemporaryDirectory(dir=sys.argv[2] if len(sys.argv)>2 else None) as d:
    p, bk = d+"/disk", d+"/bk"
    mk(p); o = tables(p); r = run(p,"plan",100); ok(r.returncode==0 and tables(p)==o, "plan writes nothing", r)
    for a in (["plan"],["plan","x"],["apply",100],["plan",0],["zap",1],[]): ok(run(p,*a).returncode==2 and tables(p)==o, f"rejects {a}")
    for g in (10,430,99999): ok(run(p,"apply",g,bk).returncode==1 and tables(p)==o and not os.path.exists(bk), f"refuses size {g}")
    n0,e0 = parse(p); r = run(p,"apply",100,bk); n1,e1 = parse(p); u0,u1,l = e0["userdata"],e1["userdata"],e1["linux"]
    ok(r.returncode==0 and (n0,n1)==(32,64), "full table grows 32 -> 64 entries", r)
    ok(u1[1]==u0[1] and l[1]==u1[2]+1 and l[2]==u0[2] and l[1]%256==0 and (l[2]-l[1]+1)*S>=100*G, "linux sits at the end, adjacent, aligned")
    ok(all(e1[k]==v for k,v in e0.items() if k!="userdata") and u1[3]==u0[3] and u1[0]==u0[0], "all other partitions unchanged")
    with open(p,"rb") as f:
        f.seek(u1[1]*S); z = f.read(8<<20); ok(z[:4<<20]==bytes(4<<20) and z[4<<20:]==b"\xf2"*(4<<20), "exactly 4 MiB of userdata blanked")
    ok(run(p,"apply",50,d+"/b2").returncode==1, "second run refused")
    good = open(bk,"rb").read(); cur = tables(p)
    for off in (0,9,30,37,41,5000,9000,len(good)//2,len(good)-1):
        x = bytearray(good); x[off] ^= 1; open(d+"/bad","wb").write(x); r = run(p,"undo",d+"/bad"); ok(r.returncode==3 and tables(p)==cur, f"undo refuses a file damaged at {off}", r)
    open(d+"/bad","wb").write(good[:-1]); ok(run(p,"undo",d+"/bad").returncode==3 and tables(p)==cur, "undo refuses a cut-off file")
    ok(run(p,"undo",bk).returncode==0 and tables(p)==o, "undo restores the tables byte for byte")
    os.unlink(bk); mk(p,n=64,used=40); run(p,"apply",64,bk); n1,e1 = parse(p); ok(n1==64 and "linux" in e1, "free entry used without growing")
    os.unlink(bk); mk(p,after=True); o = tables(p); ok(run(p,"apply",100,bk).returncode==1 and tables(p)==o, "refuses when userdata is not last")
    mk(p,gap=False); o = tables(p); ok(run(p,"apply",100,bk).returncode==1 and tables(p)==o, "refuses when the entry table cannot grow")
    for off in (2*S+9,-5*S+9):
        mk(p); f = open(p,"r+b"); f.seek(off, 0 if off>0 else 2); x=f.read(1); f.seek(off, 0 if off>0 else 2); f.write(bytes([x[0]^1])); f.close(); o = tables(p)
        ok(run(p,"apply",100,bk).returncode==1 and tables(p)==o, f"damaged table at {off}: nothing written")
    mk(p); o = tables(p); open(bk,"w").close(); ok(run(p,"apply",100,bk).returncode==1 and tables(p)==o, "existing backup file is never overwritten")
print("all passed")
