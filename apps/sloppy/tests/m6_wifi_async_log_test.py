#!/usr/bin/env python3
"""Check real M6 Wi-Fi scan dispatch from a player's unmodified sloppy.log."""
import re
import sys
from pathlib import Path

lines = Path(sys.argv[1]).read_text(errors="replace").splitlines()
begins = [i for i, line in enumerate(lines) if "wf begin job=3 thread=" in line]
assert begins, "no instrumented SCAN in the device log"
run = "\n".join(lines[begins[-1]:])
start = re.search(r"wf begin job=3 thread=(\d+)", run)
end = re.search(r"wf begin done job=3 thread=(\d+) dt=(\d+) ms", run)
worker = re.search(r"wf worker job=3 thread=(\d+) dt=(\d+) ms ok=(\d+)", run)
assert start and end and worker, "SCAN begin/worker/done incomplete"
assert start[1] == end[1], "begin returned on another thread"
assert int(end[2]) < 100, f"UI blocked in wf_begin for {end[2]} ms"
assert start[1] != worker[1], "SCAN worker ran on the UI thread"
assert worker[3] == "1" and re.search(r"wifi job 3 ok=1 count=[1-9]", run), "scan result not delivered"
print(f"M6_WIFI_ASYNC_OK dispatch_ms={end[2]} worker_ms={worker[2]} ui_thread={start[1]} worker_thread={worker[1]}")
