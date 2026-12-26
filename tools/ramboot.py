#!/usr/bin/env python3
"""ramboot.py IMAGE LOGDIR [SECONDS]: from HyperOS (USB debugging) or Fastboot, start IMAGE in RAM only and wait for its USB network. Writes nothing to the tablet."""
import os, subprocess, sys, time, urllib.request
img, out = sys.argv[1:3]; lim = int(sys.argv[3]) if len(sys.argv) > 3 else 120; os.makedirs(out, exist_ok=True); t0 = time.time()
op = urllib.request.build_opener(urllib.request.ProxyHandler({})); here = os.path.dirname(os.path.abspath(__file__))
def sh(*a, t=60):
    r = subprocess.run(a, capture_output=True, timeout=t); return (r.stdout + r.stderr).decode("utf-8", "replace").strip()
def log(*a): print(f"[{time.time()-t0:5.0f}s]", *a, flush=True)
if not sh("fastboot", "devices"):
    if "\tdevice" not in sh("adb", "devices"): sys.exit("tablet not found in Fastboot or HyperOS")
    log("HyperOS -> Fastboot", sh("adb", "reboot", "bootloader"))
    while not sh("fastboot", "devices"):
        if time.time() - t0 > 90: sys.exit("no Fastboot after 90 s")
        time.sleep(1)
for k, v in (("product", "muyu"), ("current-slot", os.environ.get("PAD_SLOT", "b")), ("unlocked", "yes")):
    r = sh("fastboot", "getvar", k); assert f"{k}: {v}" in r, r
log("checks ok: muyu, slot", os.environ.get("PAD_SLOT", "b") + ", unlocked"); log(sh("fastboot", "boot", img)); t1 = time.time(); last = ""
while time.time() - t1 < lim:
    u = sh(sys.executable, os.path.join(here, "usbdesc.py"), "1d6b", "0104"); u = " / ".join(l for l in u.splitlines() if l.startswith(("hub", "cfg#", "config desc: ERROR", "device not")))
    if u != last: log("usb:", u); last = u
    try:
        for f in ("dmesg.txt", "slot.txt", "slots.txt", "partitions.txt"): open(os.path.join(out, f), "wb").write(op.open("http://172.16.42.1/" + f, timeout=3).read())
        log("REACHABLE, logs saved"); sys.exit(0)
    except OSError as e: pass
    time.sleep(1)
log("NOT REACHABLE"); print(sh("powershell", "-NoProfile", "-Command", "Get-PnpDevice -PresentOnly | ? InstanceId -match 'VID_1D6B&PID_0104' | ft Status,Class,Problem,InstanceId -auto | Out-String -Width 150")); sys.exit(1)
