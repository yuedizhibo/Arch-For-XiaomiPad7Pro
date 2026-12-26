#!/usr/bin/env python3
"""watchpad.py SECONDS OUTDIR: log every USB state change of the tablet; if the installer answers, save its logs. Read-only."""
import os, subprocess, sys, time, urllib.request
here = os.path.dirname(os.path.abspath(__file__)); end = time.time() + int(sys.argv[1]); out = sys.argv[2]; os.makedirs(out, exist_ok=True)
op = urllib.request.build_opener(urllib.request.ProxyHandler({})); last = None; saved = 0
def sh(*a):
    try: return subprocess.run(a, capture_output=True, timeout=15).stdout.decode("utf-8", "replace").strip()
    except Exception as e: return f"{type(e).__name__}"
while time.time() < end:
    fb = sh("fastboot", "devices").split("\t")[-1] if sh("fastboot", "devices") else ""
    u = sh(sys.executable, os.path.join(here, "usbdesc.py"), "1d6b", "0104"); st = (fb, u)
    if st != last: print(time.strftime("%H:%M:%S"), "fastboot:", fb or "-", "| usb:", u[:900], flush=True); last = st
    if fb: print("IN FASTBOOT", flush=True); break
    if "status 1" in u and not saved:
        for f in ("dmesg.txt", "slot.txt", "slots.txt", "partitions.txt"):
            try: b = op.open("http://172.16.42.1/" + f, timeout=4).read(); open(os.path.join(out, f), "wb").write(b); saved = 1; print("saved", f, len(b), flush=True)
            except Exception as e: print(f, type(e).__name__, flush=True); break
        if saved: print("INSTALLER REACHABLE", flush=True); break
    time.sleep(1)
print("watch ended", time.strftime("%H:%M:%S"))
