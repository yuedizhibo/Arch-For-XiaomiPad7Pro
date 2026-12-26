#!/usr/bin/env python3
"""packboot.py KERNEL OUT - Android boot image v4, kernel only (same shape as the stock muyu boot.img)."""
import struct, sys
MAX = 64 << 20   # known-good loader limit reported for this device; the partition itself is 96 MiB
k = open(sys.argv[1], "rb").read()
assert k[56:60] == b"ARM\x64", "not an arm64 Image"
osv = ((14 << 14) << 11) | ((2026 - 2000) << 4 | 10)
h = struct.pack("<8sIIII4I", b"ANDROID!", len(k), 0, osv, 1584, 0, 0, 0, 0) + struct.pack("<I1536sI", 4, b"", 0)
assert len(h) == 1584
pad = lambda b: b + bytes(-len(b) % 4096)
o = pad(h) + pad(k)
assert len(o) <= MAX, f"image is {len(o)} bytes, over the 64 MiB limit"
open(sys.argv[2], "wb").write(o); print(sys.argv[2], len(o), "bytes")
