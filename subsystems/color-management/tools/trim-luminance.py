#!/usr/bin/env python3
"""Land the lived white on an exact luminance, between two OSD notches.

The panel's brightness control is integer 0-100 and one step is about 2.4 %, so a target
that falls between two notches cannot be reached with it. The warm layer's multipliers are
the finer dial: scaling all three by the same factor moves luminance without moving the
ratio between channels, so the white point stays where it was fitted.

It is not a linear dial. The multipliers scale the ENCODED signal and the panel decodes it
with a curve near a 2.2 power, so a k on the ramp is roughly k^2.2 on the light. The first
step uses that as an estimate and every step after it is measured, because the panel's curve
is not exactly a power (§19.1) and the estimate is only good to a few tenths of a percent.

Start ABOVE the target: the multipliers only attenuate, so from below there is nothing to
give. Pick the OSD notch above the target and trim down onto it.

    ./trim-luminance.py --target 41.8 --ccss <file>
"""

import argparse
import importlib.util
import json
import os
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

from meter import Meter, spotread_argv  # noqa: E402

_spec = importlib.util.spec_from_file_location("run_lg_session", HERE / "run-lg-session.py")
_session = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_session)

launch_browser, close_browser = _session.launch_browser, _session.close_browser
meter_present, warmth_engine = _session.meter_present, _session.warmth_engine
keep_awake, release_awake, locked = _session.keep_awake, _session.release_awake, _session.locked

WHITE = """<!doctype html><meta charset="utf-8"><title>trim</title>
<style>html,body{margin:0;height:100%;background:#fff}</style>"""

LO, HI = 0.05, 1.0


def xy(v):
    s = sum(v)
    return (v[0] / s, v[1] / s) if s else (0.0, 0.0)


def multipliers():
    r = subprocess.run(["device-manager", "warmth", "--json"], capture_output=True, text=True)
    m = json.loads(r.stdout).get("multipliers") or {}
    return (float(m["red"]), float(m["green"]), float(m["blue"]))


def apply(m):
    subprocess.run(["device-manager", "warmth-set",
                    f"{m[0]:.4f}", f"{m[1]:.4f}", f"{m[2]:.4f}"], capture_output=True)
    subprocess.run(["device-manager", "warmth-engine", "gamma-hold"], capture_output=True)
    for _ in range(40):
        time.sleep(0.25)
        if warmth_engine() == "gamma-hold":
            break
    time.sleep(0.6)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--target", type=float, required=True, help="cd/m2")
    ap.add_argument("--ccss")
    ap.add_argument("-y", dest="dtype", default="l")
    ap.add_argument("--gamma", type=float, default=2.2, help="first-step estimate only")
    ap.add_argument("--iters", type=int, default=5)
    ap.add_argument("--tol", type=float, default=0.05, help="cd/m2 close enough")
    ap.add_argument("--log")
    args = ap.parse_args()
    sys.stdout.reconfigure(line_buffering=True)

    if not meter_present():
        sys.exit("no meter")
    if locked():
        sys.exit("session locked")

    start = multipliers()
    html = os.path.join(tempfile.mkdtemp(prefix="trim-"), "white.html")
    open(html, "w").write(WHITE)
    interrupted = []
    signal.signal(signal.SIGINT, lambda *_: interrupted.append(True))

    browser = meter = awake = None
    log = open(args.log, "w") if args.log else None
    best = (None, float("inf"), None)
    try:
        awake = keep_awake()
        browser = launch_browser("file://" + html)
        time.sleep(2.0)
        out = tempfile.mktemp(prefix="trim-spotread-", suffix=".txt")
        meter = Meter(spotread_argv(out, args.dtype, "a", args.ccss), out + ".log")
        meter.wait_ready()

        def emit(s):
            print(s)
            if log:
                log.write(s + "\n")
                log.flush()

        def probe(m, label):
            apply(m)
            v = meter.read()
            p, e = xy(v), abs(v[1] - args.target)
            emit(f"  {label:16} k={m[0]/start[0]:.5f}  R {m[0]:.4f} G {m[1]:.4f} B {m[2]:.4f}"
                 f"   {v[1]:7.3f} cd/m2  {p[0]:.4f},{p[1]:.4f}   off by {v[1]-args.target:+.3f}")
            nonlocal best
            if e < best[1]:
                best = (m, e, (v[1], p))
            return v[1]

        emit(f"# trimming to {args.target} cd/m2\n")
        y = probe(start, "as it stands")
        if y < args.target:
            emit(f"\n  !! {y:.2f} is already BELOW {args.target}. The multipliers only "
                 f"attenuate,\n     so go up one OSD notch and rerun.")
        else:
            k = 1.0
            for i in range(args.iters):
                if interrupted or best[1] <= args.tol:
                    break
                # First step from the power estimate, afterwards from what was measured.
                k *= (args.target / y) ** (1.0 / args.gamma)
                cand = tuple(min(HI, max(LO, s * k)) for s in start)
                y = probe(cand, f"step {i + 1}")
        emit("")
    finally:
        if meter:
            meter.close()
        close_browser(browser)
        release_awake(awake)

    if best[0]:
        m, _, (Y, p) = best
        line = (f"  === closest ===\n"
                f"    R {m[0]:.4f}  G {m[1]:.4f}  B {m[2]:.4f}   "
                f"(x{m[0]/start[0]:.5f} on the fitted values)\n"
                f"    {Y:.2f} cd/m2, white {p[0]:.4f},{p[1]:.4f}\n"
                f"    was R {start[0]:.4f} G {start[1]:.4f} B {start[2]:.4f}")
        print(line)
        if log:
            log.write(line + "\n")
        apply(m)
    if log:
        log.close()


if __name__ == "__main__":
    main()
