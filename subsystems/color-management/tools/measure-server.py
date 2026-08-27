#!/usr/bin/env python3
"""Drive patch-display.html and spotread together. No keypresses per patch.

    measure-server.py --out <logfile> [--set srgb|p3] [--patches 0,8,13,18]

Serves this directory on --port. Open on the display under test:

    http://<this-host>:8000/patch-display.html?drive=1

Then the driver, per patch: set the patch, wait for the page to acknowledge that
the compositor has actually shown it, wait --settle seconds, fire one reading.

Why the page is driven rather than the meter watching for a color change: two
adjacent patches in the sRGB set are both #000000 (black and gray 0%), so a
change detector cannot see the boundary and would silently misalign every
reading after it. Here the driver knows the index because it chose it.

spotread writes <logfile> itself, in the same format as a hand-run session, and
only flushes on a clean exit, so Ctrl-C is handled: it quits the instrument
properly and keeps whatever was read.
"""

import argparse
import http.server
import json
import os
import signal
import socket
import sys
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import analyze  # noqa: E402
from meter import Meter, spotread_argv  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))


state = {"index": 0, "set": "srgb", "generation": 0}
acked = {"generation": -1}
counts = {}
lock = threading.Lock()


class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **kw):
        super().__init__(*a, directory=HERE, **kw)

    def log_message(self, *a):
        pass  # the driver's own progress is the only output worth having

    def _json(self, obj):
        body = json.dumps(obj).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path.startswith("/state"):
            with lock:
                self._json(dict(state))
            return
        super().do_GET()

    def do_POST(self):
        n = int(self.headers.get("Content-Length", 0))
        try:
            body = json.loads(self.rfile.read(n) or b"{}")
        except Exception:
            body = {}
        if self.path == "/hello":
            with lock:
                counts.update(body.get("counts", {}))
                if body.get("driveCodes"):
                    counts["_driveCodes"] = dict(body["driveCodes"])
        elif self.path == "/ack":
            with lock:
                acked["generation"] = body.get("generation", -1)
        self._json({"ok": True})


def lan_ip():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("192.0.2.1", 1))  # TEST-NET-1, never routed; just picks the iface
        return s.getsockname()[0]
    finally:
        s.close()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True, help="spotread log file")
    ap.add_argument("--set", default="srgb", choices=analyze.set_names())
    ap.add_argument("--patches", help="comma-separated indices; default is all")
    ap.add_argument("--settle", type=float, default=2.0,
                    help="seconds between patch shown and reading fired")
    ap.add_argument("--port", type=int, default=8000)
    ap.add_argument("-y", dest="dtype", default="l", help="spotread display type")
    ap.add_argument("--ccss", help="spectral correction .ccss (overrides -y)")
    ap.add_argument("--avg", default="a", help="spotread -Y averaging; '' to disable")
    args = ap.parse_args()

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)

    srv = http.server.ThreadingHTTPServer(("0.0.0.0", args.port), Handler)
    threading.Thread(target=srv.serve_forever, daemon=True).start()

    page = "patch-display-p3.html" if args.set == "p3" else "patch-display.html"
    url = f"http://{lan_ip()}:{args.port}/{page}?drive=1"
    print(f"\n  Open this on the display under test, then fullscreen it:\n\n    {url}\n")
    print("  Waiting for the page to connect... (Ctrl-C to give up)")

    while True:
        with lock:
            if counts:
                break
        time.sleep(0.2)

    total = counts.get(args.set)
    if not total:
        sys.exit(f"page did not report a size for set '{args.set}'")

    # The crosstalk codes are derived from the shipped matrix, and the page carries its
    # own copy because it is JavaScript. Check them rather than trust them: a stale code
    # measures a drive level the clamp does not use, and nothing downstream can tell.
    derived = analyze.derived_codes()
    if args.set in derived:
        reported = counts.get("_driveCodes") or {}
        got = reported.get(args.set)
        want = derived[args.set]
        if got is None:
            sys.exit(f"the page did not report drive codes for '{args.set}'; it is older "
                     f"than the matrix check and cannot be trusted for this set")
        if list(got) != list(want):
            sys.exit(f"drive codes disagree for '{args.set}': the page drives {list(got)}, "
                     f"the shipped matrix encodes to {list(want)}. Update the constants in "
                     f"patch-display.html (or the matrix changed and the page did not).")
    if args.patches:
        order = [int(v) for v in args.patches.split(",")]
        bad = [i for i in order if not 0 <= i < total]
        if bad:
            sys.exit(f"patch indices out of range for '{args.set}' (0..{total-1}): {bad}")
    else:
        order = list(range(total))

    print(f"  Page connected. Set '{args.set}', {len(order)} patches, "
          f"{args.settle}s settle.\n")

    meter = Meter(spotread_argv(args.out, args.dtype, args.avg, args.ccss),
                  args.out + ".spotread-log")
    interrupted = False

    def on_sigint(sig, frm):
        nonlocal interrupted
        interrupted = True

    signal.signal(signal.SIGINT, on_sigint)

    done = 0
    prev = None
    warned = 0
    try:
        meter.wait_ready()
        print("  Instrument ready.\n")
        for n, i in enumerate(order, 1):
            if interrupted:
                print("\n  Interrupted. Closing the instrument so the log is kept.")
                break
            with lock:
                state["index"] = i
                state["set"] = args.set
                state["generation"] += 1
                want = state["generation"]

            deadline = time.time() + 15
            while time.time() < deadline:
                with lock:
                    if acked["generation"] == want:
                        break
                if interrupted:
                    break
                time.sleep(0.05)
            else:
                raise RuntimeError(
                    f"page never acknowledged patch {i}. Is it still open and "
                    "on ?drive=1 ?")

            if interrupted:
                print("\n  Interrupted. Closing the instrument so the log is kept.")
                break

            time.sleep(args.settle)
            xyz = meter.read()
            done += 1
            print(f"  [{n:>3}/{len(order)}]  patch {i:>2}  "
                  f"XYZ {xyz[0]:9.4f} {xyz[1]:9.4f} {xyz[2]:9.4f}")
            # This meter is deterministic for an unchanging field (results doc 24.4), so a
            # byte-identical repeat is proof the panel showed the same thing twice -- not a
            # coincidence. The ack handshake should make that impossible, which is exactly
            # why it is worth shouting about: if it happens, an assumption has broken.
            if prev is not None and xyz == prev:
                warned += 1
                print(f"  !! patch {i} read EXACTLY the same as the one before it.")
                print(f"  !! The ack said it rendered, so either the page is stuck or the")
                print(f"  !! display is not showing what the page thinks. Investigate before")
                print(f"  !! trusting this log.")
            prev = xyz
    finally:
        meter.close()
        # Leave the display in a known state and say so. Without this the panel sits on
        # whatever the last patch was -- for the sRGB set that is a dark ColorChecker
        # swatch -- with nothing on screen distinguishing "finished" from "hung".
        with lock:
            state["finished"] = True
            state["ok"] = (done == len(order) and warned == 0)
            state["note"] = (f"{done} of {len(order)} patches read"
                             + (f", {warned} suspect" if warned else ""))
            state["generation"] += 1
        time.sleep(2.5)      # let the page poll it before the server goes away
        srv.shutdown()

    print(f"\n  {done} readings written to {args.out}")
    if warned:
        print(f"  !! {warned} reading(s) were identical to the one before. NOT trustworthy.")
    elif done != len(order):
        print(f"  !! only {done} of {len(order)} patches were read.")
    else:
        print("  All patches read, none suspect.")
    if done != len(order):
        print(f"  !! expected {len(order)} — the log is short, note it in NOTES.md")


if __name__ == "__main__":
    main()
