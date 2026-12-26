#!/usr/bin/env python3
"""camera_rotation.py IN.img OUT.img - set the rotation of both cameras to 0 in every device tree inside a boot image.
The panel is landscape, the old 90/270 were counted from HyperOS's portrait position. Prints offset, old and new bytes of each change."""
import struct, sys
b = bytearray(open(sys.argv[1], "rb").read()); i = 0; ch = []
while (i := b.find(b"\xd0\x0d\xfe\xed", i)) >= 0:
    n, so, to = struct.unpack_from(">III", b, i + 4)
    if 50000 < n < 400000 and b"xiaomi,muyu" in b[i:i + n]:
        p = i + so; path = []; cam = {}
        while True:
            t = struct.unpack_from(">I", b, p)[0]; p += 4
            if t == 1:
                e = b.index(0, p); path.append(b[p:e].decode()); p = (e + 4 - i & ~3) + i
            elif t == 2: path.pop()
            elif t == 3:
                l, no = struct.unpack_from(">II", b, p); p += 8; q = i + to + no; name = bytes(b[q:b.index(0, q)])
                if path[-1] == "camera@10" and name in (b"rotation", b"compatible"): cam.setdefault("/".join(path), {})[name] = (p, l)
                p += l + 3 & ~3 if False else (l + 3) & ~3
            elif t == 9: break
        for k, v in cam.items():
            at, l = v[b"rotation"]; c, cl = v[b"compatible"]; assert l == 4; ch.append((at, bytes(b[at:at + 4]), bytes(b[c:c + cl - 1]).decode()))
        i += n
    else: i += 4
assert len(ch) == 4 and {struct.unpack(">I", o)[0] for _, o, _ in ch} <= {0, 90, 270}, ch
for at, o, c in ch: b[at:at + 4] = bytes(4); print(at, o.hex(), "00000000", c)
open(sys.argv[2], "wb").write(b)
