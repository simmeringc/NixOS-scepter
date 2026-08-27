#!/usr/bin/env python3
"""Is the monitor's sharpness control adding edges, or just not removing them?

The colorimeter cannot see sharpness directly — it integrates a flat field, and edge
enhancement is spatial. But the two possibilities have measurable signatures if the right
patterns are shown, and this is the one spatial question the instrument can answer.

  A flat field has no edges, so no spatial processing can touch it. Those are the controls:
  if they move between two sharpness settings, something other than sharpness changed and
  the run is void.

  A 1px black/white checkerboard is entirely edges at full contrast, and it detects BLUR.
  Unfiltered, the panel emits half black and half white, whose mean LINEAR luminance is 0.5
  of white. Averaged by a smoothing filter it emits mid-grey instead, about 0.216 of white
  on a 2.2-ish curve. A 2x difference — impossible to miss.

  Overshoot needs 64/191 stripes. A 0/255 pattern cannot show it: the values are already at
  the rails so the overshoot clips. With headroom on both sides, symmetric overshoot in code
  space raises the LINEAR mean because the response is a curve, so sharpening reads brighter.

So: run it at one sharpness setting, change the setting on the OSD, run it again, and diff.

    ./probe-sharpness.py --ccss <file> --label sharp100 --out <dir>
"""

import argparse
import http.server
import importlib.util
import json
import os
import signal
import socketserver
import sys
import tempfile
import threading
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

from meter import Meter, spotread_argv  # noqa: E402

_spec = importlib.util.spec_from_file_location("run_lg_session", HERE / "run-lg-session.py")
_session = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_session)

launch_browser, close_browser = _session.launch_browser, _session.close_browser
meter_present, locked = _session.meter_present, _session.locked
keep_awake, release_awake = _session.keep_awake, _session.release_awake

# Must match PATTERNS in sharpness-probe.html, in order.
PATTERNS = [
    "flat white 255", "flat black 0", "flat grey 128",
    "checker 1px 0/255", "stripes 1px 0/255", "stripes 2px 0/255",
    "stripes 4px 0/255", "flat grey 64", "flat grey 191",
    "stripes 1px 64/191", "stripes 4px 64/191",
]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ccss")
    ap.add_argument("-y", dest="dtype", default="l")
    ap.add_argument("--label", required=True, help="e.g. sharp100")
    ap.add_argument("--out", required=True, help="directory for the log")
    ap.add_argument("--settle", type=float, default=2.5)
    ap.add_argument("--port", type=int, default=8761)
    args = ap.parse_args()
    sys.stdout.reconfigure(line_buffering=True)

    if not meter_present():
        sys.exit("no meter")
    if locked():
        sys.exit("session locked")

    root = tempfile.mkdtemp(prefix="sharpprobe-")
    (Path(root) / "sharpness-probe.html").write_text(
        (HERE / "sharpness-probe.html").read_text())
    state = Path(root) / "state.json"
    state.write_text(json.dumps({"index": -1}))

    class Quiet(http.server.SimpleHTTPRequestHandler):
        def __init__(self, *a, **kw):
            super().__init__(*a, directory=root, **kw)

        def log_message(self, *a):
            pass

    socketserver.ThreadingTCPServer.allow_reuse_address = True
    srv = socketserver.ThreadingTCPServer(("127.0.0.1", args.port), Quiet)
    srv.allow_reuse_address = True
    threading.Thread(target=srv.serve_forever, daemon=True).start()

    interrupted = []
    signal.signal(signal.SIGINT, lambda *_: interrupted.append(True))

    browser = meter = awake = None
    out = Path(args.out) / f"70-sharpness-{args.label}.txt"
    out.parent.mkdir(parents=True, exist_ok=True)
    rows = []
    try:
        awake = keep_awake()
        browser = launch_browser(f"http://127.0.0.1:{args.port}/sharpness-probe.html")
        time.sleep(2.5)
        spot = tempfile.mktemp(suffix=".txt")
        meter = Meter(spotread_argv(spot, args.dtype, "a", args.ccss), spot + ".log")
        meter.wait_ready()

        print(f"\n  {args.label}:  {'pattern':<22} {'Y cd/m2':>9}  {'x':>7} {'y':>7}")
        for i, name in enumerate(PATTERNS):
            if interrupted:
                break
            state.write_text(json.dumps({"index": i}))
            time.sleep(args.settle)
            X, Y, Z = meter.read()
            s = X + Y + Z
            x, y = (X / s, Y / s) if s else (0.0, 0.0)
            rows.append((name, Y, x, y))
            print(f"          {name:<22} {Y:9.4f}  {x:7.4f} {y:7.4f}")
    finally:
        if meter:
            meter.close()
        close_browser(browser)
        release_awake(awake)
        srv.shutdown()

    with open(out, "w") as fh:
        fh.write(f"# sharpness probe, label={args.label}\n")
        fh.write(f"# {'pattern':<22} {'Y':>10} {'x':>9} {'y':>9}\n")
        for name, Y, x, y in rows:
            fh.write(f"{name:<24}\t{Y:.4f}\t{x:.6f}\t{y:.6f}\n")
    print(f"\n  -> {out}")


if __name__ == "__main__":
    main()
