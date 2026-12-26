#!/usr/bin/env python3
"""trylinux.py: from Fastboot, start out/boot-linux.img in RAM and wait until Linux answers over USB (SSH port). Writes nothing to the boot partitions."""
import os, socket, subprocess, sys, time
here = os.path.dirname(os.path.abspath(__file__)); img = os.path.join(here, "..", "out", "boot-linux.img"); t0 = time.time()
def sh(*a, t=60): r = subprocess.run(a, capture_output=True, timeout=t); return (r.stdout + r.stderr).decode("utf-8", "replace").strip()
def log(*a): print(f"[{time.time()-t0:4.0f}s]", *a, flush=True)
while not sh("fastboot", "devices"):
    if time.time() - t0 > 60: sys.exit("no Fastboot")
    time.sleep(1)
for k, v in (("product", "muyu"), ("current-slot", os.environ.get("PAD_SLOT", "b")), ("unlocked", "yes")): r = sh("fastboot", "getvar", k); assert f"{k}: {v}" in r, r
log(sh("fastboot", "boot", img)); last = ""; t1 = time.time()
while time.time() - t1 < 150:
    u = sh(sys.executable, os.path.join(here, "usbdesc.py"), "1d6b", "0104"); u = " / ".join(l[-60:] for l in u.splitlines() if l.startswith(("cfg#", "device not")))
    if u != last: log("usb:", u); last = u
    try:
        with socket.create_connection(("172.16.42.1", 22), timeout=2) as c: log("SSH ANSWERS", c.recv(60)); sys.exit(0)
    except OSError: pass
    if sh("fastboot", "devices"): log("back in Fastboot"); sys.exit(2)
    if "\tdevice" in sh("adb", "devices"): log("HyperOS came up instead"); sys.exit(3)
    time.sleep(1)
log("no answer"); sys.exit(1)
