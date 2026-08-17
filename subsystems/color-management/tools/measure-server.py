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
import pty
import re
import select
import signal
import socket
import sys
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))

PROMPT = re.compile(r"any other key to take a reading:")
RESULT = re.compile(r"Result is XYZ:\s*([-\d.]+)\s+([-\d.]+)\s+([-\d.]+)")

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
        elif self.path == "/ack":
            with lock:
                acked["generation"] = body.get("generation", -1)
        self._json({"ok": True})


class Meter:
    """One spotread session, spoken to over a pty."""

    def __init__(self, argv, debug_path):
        self.debug = open(debug_path, "w")
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            os.execvp(argv[0], argv)
        self.buf = ""

    def _pump(self, pattern, timeout):
        deadline = time.time() + timeout
        while time.time() < deadline:
            m = pattern.search(self.buf)
            if m:
                self.buf = self.buf[m.end():]
                return m
            r, _, _ = select.select([self.fd], [], [], 0.2)
            if not r:
                continue
            try:
                chunk = os.read(self.fd, 4096).decode(errors="replace")
            except OSError:
                break
            if not chunk:
                break
            self.buf += chunk
            self.debug.write(chunk)
            self.debug.flush()
        return None

    def wait_ready(self, timeout=30):
        if not self._pump(PROMPT, timeout):
            raise RuntimeError(
                "spotread never showed its prompt. Tail of what it said:\n"
                + self.buf[-800:])

    def read(self, timeout=60):
        os.write(self.fd, b"\n")
        m = self._pump(RESULT, timeout)
        if not m:
            raise RuntimeError(
                "no reading came back. Tail of what spotread said:\n"
                + self.buf[-800:])
        xyz = tuple(float(v) for v in m.groups())
        self._pump(PROMPT, 15)
        return xyz

    def close(self):
        try:
            os.write(self.fd, b"q\n")
            time.sleep(1.5)
        except OSError:
            pass
        try:
            os.waitpid(self.pid, os.WNOHANG)
        except OSError:
            pass
        self.debug.close()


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
    ap.add_argument("--set", default="srgb", choices=["srgb", "p3"])
    ap.add_argument("--patches", help="comma-separated indices; default is all")
    ap.add_argument("--settle", type=float, default=2.0,
                    help="seconds between patch shown and reading fired")
    ap.add_argument("--port", type=int, default=8000)
    ap.add_argument("-y", dest="dtype", default="l", help="spotread display type")
    ap.add_argument("--avg", default="a", help="spotread -Y averaging; '' to disable")
    args = ap.parse_args()

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)

    srv = http.server.ThreadingHTTPServer(("0.0.0.0", args.port), Handler)
    threading.Thread(target=srv.serve_forever, daemon=True).start()

    url = f"http://{lan_ip()}:{args.port}/patch-display.html?drive=1"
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
    if args.patches:
        order = [int(v) for v in args.patches.split(",")]
        bad = [i for i in order if not 0 <= i < total]
        if bad:
            sys.exit(f"patch indices out of range for '{args.set}' (0..{total-1}): {bad}")
    else:
        order = list(range(total))

    print(f"  Page connected. Set '{args.set}', {len(order)} patches, "
          f"{args.settle}s settle.\n")

    argv = ["spotread", "-e", "-x", "-y", args.dtype]
    if args.avg:
        argv += ["-Y", args.avg]
    argv.append(args.out)

    meter = Meter(argv, args.out + ".spotread-log")
    interrupted = False

    def on_sigint(sig, frm):
        nonlocal interrupted
        interrupted = True

    signal.signal(signal.SIGINT, on_sigint)

    done = 0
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
    finally:
        meter.close()
        srv.shutdown()

    print(f"\n  {done} readings written to {args.out}")
    if done != len(order):
        print(f"  !! expected {len(order)} — the log is short, note it in NOTES.md")


if __name__ == "__main__":
    main()
