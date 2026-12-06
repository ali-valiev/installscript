#!/usr/bin/env python3
"""Brief notification whenever the keyboard layout changes (Alt+Shift). Listens on Hyprland's event socket."""
import os
import socket
import subprocess
import time

rt = os.environ["XDG_RUNTIME_DIR"]
sig = os.environ["HYPRLAND_INSTANCE_SIGNATURE"]
s = socket.socket(socket.AF_UNIX)
s.connect(f"{rt}/hypr/{sig}/.socket2.sock")

last, seen = None, 0.0
buf = b""
while True:
    data = s.recv(4096)
    if not data:
        break
    buf += data
    *lines, buf = buf.split(b"\n")
    for line in lines:
        ev, _, arg = line.decode(errors="replace").partition(">>")
        if ev != "activelayout":
            continue
        layout = arg.split(",", 1)[-1]
        now = time.monotonic()
        if layout == last and now - seen < 0.5:   # several keyboards report the same switch
            continue
        if last is not None:                        # skip the initial report at login
            subprocess.Popen(["notify-send", "-t", "900", "-u", "low",
                              "-h", "string:x-canonical-private-synchronous:layout",
                              "Keyboard layout", layout])
        last, seen = layout, now
