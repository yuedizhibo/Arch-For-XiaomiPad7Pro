#!/usr/bin/env python3
"""Drive bootmenu with a file framebuffer and FIFO input events."""
import os, struct, subprocess, sys, tempfile, time
from concurrent.futures import ThreadPoolExecutor
B = os.path.abspath(sys.argv[1]); PNG = sys.argv[2] if len(sys.argv) > 2 else None
UP, DN, PW, EN = 115, 114, 116, 28
def case(name, args, keys, want, shot=None, maxt=None):
    with tempfile.TemporaryDirectory() as d:
        fb, inp = d+"/fb", d+"/in"; os.mkdir(inp); os.mkfifo(inp+"/event0")
        w = os.open(inp+"/event0", os.O_RDWR)
        with open(fb, "wb") as f: f.truncate(3200*2136*4)
        t = time.time()
        p = subprocess.Popen([B, *args], env={"BOOTMENU_FB": fb, "BOOTMENU_INPUT": inp}, stdout=subprocess.PIPE, text=True)
        time.sleep(1.2)
        for k in keys:
            for v in (1, 0): os.write(w, struct.pack("<qqHHi", 0, 0, 1, k, v) + struct.pack("<qqHHi", 0, 0, 0, 0, 0))
            time.sleep(0.25)
        if shot:
            time.sleep(.6); raw = open(fb, "rb").read()
            sys.path.insert(0, os.environ.get("PYLIB", "")); from PIL import Image
            Image.frombuffer("RGBA", (3200, 2136), raw, "raw", "BGRA", 0, 1).convert("RGB").resize((1200, 801)).save(shot)
        try: rc = p.wait(timeout=maxt or 6)
        except subprocess.TimeoutExpired: rc = "still waiting"; p.kill()
        out = p.stdout.read().strip(); os.close(w)
        good = rc == want
        return good, f"{'ok  ' if good else 'FAIL'} {name}: rc={rc} want={want} out={out} {time.time()-t:.1f}s"
C = [("timeout boots linux", ["--timeout","3"], [], 10), ("timeout boots android default", ["--timeout","3","--default","android"], [], 11),
     ("vol-up then power = android", [], [UP, PW], 11), ("power = linux", [], [PW], 10), ("vol-down = fastboot", [], [DN, PW], 12),
     ("down down = power off", [], [DN, DN, PW], 13), ("wraps around", [], [DN, DN, DN, PW], 11), ("keyboard enter", [], [EN], 10),
     ("no linux: timeout falls to android", ["--timeout","3","--no-linux"], [], 11), ("no linux: linux not selectable", ["--no-linux"], [DN, PW], 12),
     ("moving stops the countdown", ["--timeout","3"], [UP], "still waiting"), ("bad argument", ["--x"], [], 2)]
if PNG: C += [("shot", ["--timeout","12"], [], "still waiting", PNG+"/menu.png", 1), ("shot2", ["--no-linux","--error"], [], "still waiting", PNG+"/menu_error.png", 1)]
with ThreadPoolExecutor(4) as ex: R = list(ex.map(lambda c: case(*c), C))
print("\n".join(r[1] for r in R)); sys.exit(not all(r[0] for r in R))
