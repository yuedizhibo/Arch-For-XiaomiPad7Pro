#!/usr/bin/env python3
"""Verify each PIL firmware: every segment present, right size, and its hash listed in the signed hash segment."""
import glob,hashlib,os,struct,sys
d=sys.argv[1]; bad=0
for mdt in sorted(glob.glob(d+"/*.mdt")):
    p=mdt[:-4]; h=open(mdt,"rb").read()
    if h[4]==1: off,es,n=struct.unpack_from("<I",h,28)[0],*struct.unpack_from("<HH",h,42); f="<IIIIIIII"; ix=(1,4,6)
    else: off,es,n=struct.unpack_from("<Q",h,32)[0],*struct.unpack_from("<HH",h,54); f="<IIQQQQQQ"; ix=(2,5,1)
    ok=miss=nh=0; hs=b""
    for i in range(n):
        s=struct.unpack_from(f,h,off+i*es)
        if (s[ix[2]]>>24)&7==2: hs=open(f"{p}.b{i:02d}","rb").read()
    for i in range(n):
        s=struct.unpack_from(f,h,off+i*es); fs,fl=s[ix[1]],s[ix[2]]
        if not fs or (fl>>24)&7==2: continue
        b=f"{p}.b{i:02d}"
        if not os.path.exists(b) or os.path.getsize(b)!=fs: miss+=1; print("  MISSING/SIZE",os.path.basename(b),fs,os.path.exists(b) and os.path.getsize(b)); continue
        x=open(b,"rb").read()
        if any(a(x).digest() in hs for a in (hashlib.sha384,hashlib.sha256)): ok+=1
        else: nh+=1; print("  HASH NOT LISTED",os.path.basename(b),fs)
    bad+=miss+nh; print(os.path.basename(p),"segments",n,"hash-ok",ok,"missing",miss,"unlisted",nh)
print("RESULT","ALL OK" if not bad else f"{bad} problem(s)")
sys.exit(bool(bad))
