#!/usr/bin/env python3
"""Paced capture: you advance the patch, the script fires the meter.

    measure-paced.py --out <logfile> [--set srgb|p3] [--patches 0,11,13,15]

One keypress per patch, on the display under test. The script names the patch,
tells you to advance, counts down while the panel settles, takes the reading,
and prints it. No network between the two machines, so nothing to configure.

The countdown is the whole safety mechanism: the script cannot see the screen,
so it trusts that you advanced when told. Hit space when prompted, not after.
If you fall behind, Ctrl-C — it quits the instrument cleanly and keeps the
readings taken so far, and NOTES.md should record where it stopped.
"""

import argparse
import os
import subprocess
import shutil
import json
import signal
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import analyze  # noqa: E402
from analyze import patches as srgb_patches  # noqa: E402
from analyze import shadow_patches, crosstalk_patches  # noqa: E402
from meter import Meter, spotread_argv  # noqa: E402

P3_NAMES = ["P3 white", "P3 red", "P3 green", "P3 blue", "P3 cyan",
            "P3 magenta", "P3 yellow", "P3 gray 50%", "P3 black"]



def _rgb_of(setname, i):
    """The patch's RGB, for the readout only — a cross-check that you are where it says."""
    try:
        table = {"srgb": srgb_patches, "shadow": shadow_patches,
                 "crosstalk": crosstalk_patches,
                 "secondary": analyze.secondary_patches}[setname]()
        r, g, b = table[i][:3]
        return f"rgb({r}, {g}, {b})"
    except Exception:
        return ""


class _Readout:
    """A big fullscreen page on one of THIS machine's outputs, driven by a state file.

    The display under test belongs to the other machine, so the capture is paced by a
    countdown with no acknowledgement coming back. That makes the countdown the whole
    safety mechanism, and a safety mechanism has to be legible — over a remote stream a
    one-line terminal countdown is not.
    """

    def __init__(self, output, port):
        import http.server
        import socketserver
        import tempfile
        import threading
        here = os.path.dirname(os.path.abspath(__file__))
        self.root = tempfile.mkdtemp(prefix="paced-readout-")
        with open(os.path.join(self.root, "paced-readout.html"), "w") as fh:
            fh.write(open(os.path.join(here, "paced-readout.html")).read())
        self.state = os.path.join(self.root, "state.json")
        self._write({"n": 0, "total": 0, "name": "", "phase": "advance", "left": 0})

        root = self.root

        class Quiet(http.server.SimpleHTTPRequestHandler):
            def __init__(self, *a, **kw):
                super().__init__(*a, directory=root, **kw)

            def log_message(self, *a):
                pass

        socketserver.ThreadingTCPServer.allow_reuse_address = True
        self.srv = socketserver.ThreadingTCPServer(("127.0.0.1", port), Quiet)
        threading.Thread(target=self.srv.serve_forever, daemon=True).start()

        subprocess.run(["niri", "msg", "action", "focus-monitor", output],
                       capture_output=True)
        time.sleep(0.4)
        exe = next((p for p in map(shutil.which,
                                   ("brave", "google-chrome-stable", "chromium")) if p), None)
        self.proc = None
        self.profile = tempfile.mkdtemp(prefix="paced-readout-profile-")
        if exe:
            self.proc = subprocess.Popen(
                [exe, f"--user-data-dir={self.profile}",
                 f"--app=http://127.0.0.1:{port}/paced-readout.html", "--new-window",
                 "--no-first-run", "--no-default-browser-check", "--disable-extensions"],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            for _ in range(40):
                time.sleep(0.5)
                r = subprocess.run(["niri", "msg", "-j", "windows"],
                                   capture_output=True, text=True)
                try:
                    ws = json.loads(r.stdout or "[]")
                except ValueError:
                    ws = []
                new = [w for w in ws
                       if "paced-readout" in (w.get("app_id") or "").lower()
                       or "Paced capture" in (w.get("title") or "")]
                if new:
                    subprocess.run(["niri", "msg", "action", "focus-window",
                                    "--id", str(new[0]["id"])], capture_output=True)
                    time.sleep(0.3)
                    subprocess.run(["niri", "msg", "action", "fullscreen-window"],
                                   capture_output=True)
                    break

    def _write(self, obj):
        tmp = self.state + ".tmp"
        with open(tmp, "w") as fh:
            json.dump(obj, fh)
        os.replace(tmp, self.state)

    def set(self, **kw):
        self._write(kw)

    def finish(self, note=""):
        self._write({"finished": True, "note": note})
        time.sleep(1.5)
        if self.proc:
            self.proc.terminate()
        self.srv.shutdown()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--set", default="srgb", choices=analyze.set_names())
    ap.add_argument("--patches", help="comma-separated indices; default all")
    ap.add_argument("--settle", type=float, default=3.0,
                    help="seconds to wait after you advance, before reading")
    ap.add_argument("-y", dest="dtype", default="l")
    ap.add_argument("--ccss", help="spectral correction .ccss (overrides -y)")
    ap.add_argument("--avg", default="a")
    ap.add_argument("--readout", metavar="OUTPUT", default=None,
                    help="show a large fullscreen readout on this niri output (e.g. DP-2). "
                         "For when the display under test belongs to the other machine and "
                         "this one is only visible over a remote stream — a countdown in a "
                         "small terminal is how you lose your place at patch 23 of 43.")
    ap.add_argument("--readout-port", type=int, default=8762)
    args = ap.parse_args()

    names = {
        "srgb": lambda: [p[3] for p in srgb_patches()],
        "shadow": lambda: [p[3] for p in shadow_patches()],
        "crosstalk": lambda: [p[3] for p in crosstalk_patches()],
        "secondary": lambda: [p[3] for p in analyze.secondary_patches()],
        "p3": lambda: P3_NAMES,
    }[args.set]()
    if args.patches:
        order = [int(v) for v in args.patches.split(",")]
        bad = [i for i in order if not 0 <= i < len(names)]
        if bad:
            sys.exit(f"out of range for '{args.set}' (0..{len(names)-1}): {bad}")
    else:
        order = list(range(len(names)))

    out = os.path.abspath(args.out)
    os.makedirs(os.path.dirname(out), exist_ok=True)

    readout = _Readout(args.readout, args.readout_port) if args.readout else None

    print(f"\n  {len(order)} patches, set '{args.set}', {args.settle}s settle.")
    print(f"  Log: {out}\n")
    print(f"  Put the page on patch 1 of {len(order)} ({names[order[0]]}) and")
    input("  press Enter here to start. ")

    meter = Meter(spotread_argv(out, args.dtype, args.avg, args.ccss),
                  out + ".spotread-log")
    interrupted = False
    prev = None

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
                break
            if n > 1:
                print(f"  [{n:>3}/{len(order)}]  {names[i]:<24} -> SPACE on the display")
            else:
                print(f"  [{n:>3}/{len(order)}]  {names[i]:<24} -> already showing")
            if readout:
                readout.set(n=n, total=len(order), name=names[i],
                            rgb=_rgb_of(args.set, i), phase="advance", left=0)
            left = args.settle
            while left > 0 and not interrupted:
                print(f"\r        reading in {left:.0f}... ", end="", flush=True)
                if readout:
                    readout.set(n=n, total=len(order), name=names[i],
                                rgb=_rgb_of(args.set, i), phase="settle",
                                left=int(round(left)))
                time.sleep(min(1.0, left))
                left -= 1.0
            if interrupted:
                break
            if readout:
                readout.set(n=n, total=len(order), name=names[i],
                            rgb=_rgb_of(args.set, i), phase="read", left=0)
            xyz = meter.read()
            done += 1
            print(f"\r        XYZ {xyz[0]:9.4f} {xyz[1]:9.4f} {xyz[2]:9.4f}   ")
            # A byte-identical repeat means the stimulus did not change -- this meter is
            # deterministic for an unchanging field (results doc 24.4), so two matching
            # readings are proof the page did not advance, not a coincidence. It is the
            # only desync signal available, because nothing comes back from the machine
            # under test. Caught 2026-08-26 when patch 2 read white a second time.
            if prev is not None and xyz == prev:
                print(f"  !! patch {n} read EXACTLY the same as patch {n-1}.")
                print(f"  !! The display almost certainly did not advance. Ctrl-C and")
                print(f"  !! restart, or note patch {n} as void before trusting this log.")
                if readout:
                    readout.set(n=n, total=len(order), name=names[i],
                                rgb=_rgb_of(args.set, i), phase="read", left=0,
                                note=f"WARNING: patch {n} identical to {n-1} — did it advance?")
                    time.sleep(2.5)
            prev = xyz
    except Exception as exc:
        print(f"\n  ERROR: {exc}")
    finally:
        if interrupted:
            print("\n  Interrupted. Closing the instrument so the log is kept.")
        meter.close()
        if readout:
            readout.finish(f"{done} of {len(order)} patches read")

    print(f"\n  {done} readings written to {out}")
    if done != len(order):
        print(f"  !! expected {len(order)} — log is short, say so in NOTES.md")


if __name__ == "__main__":
    main()
