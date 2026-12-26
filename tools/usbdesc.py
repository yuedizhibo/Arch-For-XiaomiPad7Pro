#!/usr/bin/env python3
"""usbdesc.py [VID PID]: read a USB device's descriptors through its hub (what USBView does). Read-only, no admin needed."""
import ctypes as C, struct, subprocess, sys
from ctypes import wintypes as W
VID, PID = (int(x, 16) for x in (sys.argv[1:3] or ("1d6b", "0104")))
k = C.WinDLL("kernel32", use_last_error=True); s = C.WinDLL("setupapi", use_last_error=True)
class GUID(C.Structure): _fields_ = [("a", W.DWORD), ("b", W.WORD), ("c", W.WORD), ("d", C.c_ubyte * 8)]
class IFD(C.Structure): _fields_ = [("cb", W.DWORD), ("g", GUID), ("f", W.DWORD), ("r", C.c_void_p)]
HUB = GUID(0xf18a0e88, 0xc30c, 0x11d0, (C.c_ubyte * 8)(0x88, 0x15, 0, 0xa0, 0xc9, 0x06, 0xbe, 0xd8))
s.SetupDiGetClassDevsW.restype = C.c_void_p; k.CreateFileW.restype = C.c_void_p
def hubs():
    h = s.SetupDiGetClassDevsW(C.byref(HUB), None, None, 0x12); i = 0
    while True:
        d = IFD(); d.cb = C.sizeof(IFD)
        if not s.SetupDiEnumDeviceInterfaces(C.c_void_p(h), None, C.byref(HUB), i, C.byref(d)): return
        n = W.DWORD(); s.SetupDiGetDeviceInterfaceDetailW(C.c_void_p(h), C.byref(d), None, 0, C.byref(n), None)
        b = C.create_string_buffer(n.value); struct.pack_into("I", b, 0, 8)
        s.SetupDiGetDeviceInterfaceDetailW(C.c_void_p(h), C.byref(d), b, n, None, None); yield C.wstring_at(C.addressof(b) + 4); i += 1
def ctl(h, code, data, size):
    b = C.create_string_buffer(data.ljust(size, b"\0"), size); r = W.DWORD()
    ok = k.DeviceIoControl(C.c_void_p(h), code, b, size, b, size, C.byref(r), None)
    return b.raw[:r.value] if ok else C.get_last_error()
def desc(h, port, typ, idx, lang=0, n=1024):
    r = ctl(h, 0x220410, struct.pack("<IBBHHH", port, 0x80, 6, typ << 8 | idx, lang, n), 12 + n)
    return r[12:] if isinstance(r, bytes) else r
found = 0
for path in hubs():
    h = k.CreateFileW(path, 0x40000000, 2, None, 3, 0, None)
    if h in (None, C.c_void_p(-1).value): continue
    for p in range(1, 32):
        r = ctl(h, 0x220448, struct.pack("<I", p), 2048)
        if not isinstance(r, bytes): break
        d = r[4:22]
        if struct.unpack_from("<HH", d, 8) != (VID, PID): continue
        found = 1; print("hub", path[-60:], "port", p); print("device desc (cached):", d.hex(" "))
        print("cfg#", r[22], "speed", r[23], "status", struct.unpack_from("<I", r, 31)[0])
        c = desc(h, p, 2, 0); print("config desc:", c.hex(" ") if isinstance(c, bytes) else f"ERROR {c}")
        if isinstance(c, bytes):
            i = 0
            while i < len(c) and c[i]: print("  ", c[i:i + c[i]].hex(" ")); i += c[i]
        for t, n in ((0, "lang"), (1, "s1"), (2, "s2"), (3, "s3"), (4, "s4"), (5, "s5")):
            x = desc(h, p, 3, t, 0 if t == 0 else 0x409, 255); print(n, x[2:].decode("utf-16le", "replace") if isinstance(x, bytes) and t else (x.hex(" ") if isinstance(x, bytes) else f"ERROR {x}"))
        x = desc(h, p, 15, 0, 0, 255); print("BOS", x.hex(" ") if isinstance(x, bytes) else f"ERROR {x}")
    k.CloseHandle(C.c_void_p(h))
if not found: print("device not present on any hub")
