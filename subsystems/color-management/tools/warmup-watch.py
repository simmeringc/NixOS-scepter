#!/usr/bin/env python3
"""Hold white on the panel and watch it until it stops moving.

Every patch session so far has opened with a fixed wait — "well over 30 minutes",
"12 minutes at 32/100" — copied from the last session's notes. That is a guess
dressed as a procedure. A cold panel's white climbs several percent as the
backlight comes up to temperature, and a run started too early bakes that ramp
into the readings: the first patches are measured on a dimmer panel than the
last, so the transfer curve reads steeper than it is and the black floor reads
lower.

This holds a white field and reads it on an interval until the drift settles,
then says so. It writes the whole curve, so the notes can carry evidence that
the panel was stable rather than an assertion that enough time had passed.

The panel must be in the state it will be MEASURED in — same brightness, clamp
on, warm layer off. Warming at one light level and measuring at another wastes
the wait, so this refuses to start if the warm layer is still held.

    ./warmup-watch.py --ccss lg-27up850n-w-i1-pro-2.ccss --log <dir>/10-warmup.txt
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

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

from meter import Meter, spotread_argv  # noqa: E402

# run-lg-session.py is hyphenated, so it cannot be imported by name. Reach for it
# anyway rather than copying launch_browser: the "put the window on DP-3, confirm
# Chrome actually took focus, only then fullscreen" sequence has three failure
# modes already fixed there, and a second copy would carry none of the fixes.
_spec = importlib.util.spec_from_file_location(
    "run_lg_session", os.path.join(HERE, "run-lg-session.py"))
_session = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_session)

launch_browser = _session.launch_browser
close_browser = _session.close_browser
meter_present = _session.meter_present
warmth_engine = _session.warmth_engine
keep_awake = _session.keep_awake
release_awake = _session.release_awake
locked = _session.locked

WHITE_HTML = """<!doctype html><meta charset="utf-8"><title>warm-up</title>
<style>html,body{margin:0;height:100%;background:#fff}</style>
"""

MODE_FILE = os.path.expanduser("~/.config/niri/srgb-clamp-mode")


def xy(X, Y, Z):
    s = X + Y + Z
    return (X / s, Y / s) if s > 0 else (0.0, 0.0)


def clamp_mode():
    try:
        with open(MODE_FILE) as fh:
            return fh.read().strip() or "clamp"
    except FileNotFoundError:
        return "clamp"


def brightness():
    try:
        r = subprocess.run(["ddcutil", "getvcp", "0x10"], capture_output=True,
                           text=True, timeout=30)
        for tok in r.stdout.split():
            if tok.rstrip(",").isdigit():
                return int(tok.rstrip(","))
    except Exception:
        pass
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ccss")
    ap.add_argument("-y", dest="dtype", default="l")
    ap.add_argument("--interval", type=float, default=90.0,
                    help="seconds between readings (default 90)")
    ap.add_argument("--tol", type=float, default=0.25,
                    help="per-interval drift under this %% counts as settled")
    ap.add_argument("--runs", type=int, default=3,
                    help="consecutive settled intervals required (default 3)")
    ap.add_argument("--max-minutes", type=float, default=40.0)
    ap.add_argument("--log", help="write the curve here as well as stdout")
    ap.add_argument("--allow-warm", action="store_true",
                    help="warm up through the warm layer (almost never right)")
    args = ap.parse_args()

    sys.stdout.reconfigure(line_buffering=True)

    if not meter_present():
        sys.exit("no i1Display3 on USB.")

    lock = locked()
    if lock:
        sys.exit("the session is LOCKED — the patch window cannot be raised and "
                 "the meter would read the lock screen. Unlock and rerun.")
    if lock is None:
        print("  !! could not tell whether the session is locked")

    mode = clamp_mode()
    warm = warmth_engine()
    b = brightness()
    print(f"  clamp mode '{mode}', warm layer {warm}, brightness {b}")
    if warm not in (None, "off") and not args.allow_warm:
        sys.exit("the warm layer is still held. Release it "
                 "(`device-manager warmth-engine off`) so the panel warms at "
                 "the level it will be measured at, or pass --allow-warm.")
    if mode != "clamp":
        print(f"  !! clamp mode is '{mode}', not 'clamp' — warming in a "
              f"different state than a clamp-on session will measure")

    html = os.path.join(tempfile.mkdtemp(prefix="warmup-"), "white.html")
    with open(html, "w") as fh:
        fh.write(WHITE_HTML)

    interrupted = []
    signal.signal(signal.SIGINT, lambda *_: interrupted.append(True))

    browser = None
    meter = None
    awake = None
    log = open(args.log, "w") if args.log else None
    reads = []
    settled_at = None
    try:
        # A warm-up watch is the longest idle-looking stretch of the whole
        # session, and it is the one that must not be interrupted: an idle-out
        # here does not just lose readings, it takes the backlight down and
        # restarts the very warm-up being measured.
        awake = keep_awake()
        browser = launch_browser("file://" + html)
        time.sleep(2.0)

        out = tempfile.mktemp(prefix="warmup-spotread-", suffix=".txt")
        meter = Meter(spotread_argv(out, args.dtype, "a", args.ccss),
                      out + ".log")
        meter.wait_ready()

        print(f"\n  white held, reading every {args.interval:.0f}s. Settled = "
              f"{args.runs} consecutive intervals under {args.tol}%.\n")
        header = f"  {'t':>6}  {'Y cd/m2':>9}  {'d%':>7}  {'x':>7}  {'y':>7}"
        print(header)
        if log:
            log.write(f"# white warm-up, clamp={mode}, brightness={b}, "
                      f"interval={args.interval}s\n{header}\n")

        t0 = time.time()
        run = 0
        while not interrupted:
            X, Y, Z = meter.read()
            x, y = xy(X, Y, Z)
            t = time.time() - t0
            d = (Y / reads[-1][1] - 1.0) * 100.0 if reads else None
            reads.append((t, Y, x, y))
            shown = f"{d:+7.3f}" if d is not None else f"{'—':>7}"
            line = f"  {t/60:5.1f}m  {Y:9.3f}  {shown}  {x:7.4f}  {y:7.4f}"
            print(line)
            if log:
                log.write(line + "\n")
                log.flush()

            if len(reads) > 1:
                run = run + 1 if abs(d) < args.tol else 0
                # A slow monotonic ramp can hold every step under tol and still
                # travel a long way, so the window as a whole has to be flat too.
                if run >= args.runs:
                    span = reads[-(args.runs + 1)][1]
                    total = abs(reads[-1][1] / span - 1.0) * 100.0
                    if total < args.tol * 2:
                        settled_at = t
                        break
                    run = 0

            if (time.time() - t0) / 60.0 >= args.max_minutes:
                break
            for _ in range(int(args.interval * 4)):
                if interrupted:
                    break
                time.sleep(0.25)

        print()
        if interrupted:
            print("  interrupted.")
        elif settled_at is not None:
            drift = (reads[-1][1] / reads[0][1] - 1.0) * 100.0
            msg = (f"  SETTLED after {settled_at/60:.1f} min at "
                   f"{reads[-1][1]:.2f} cd/m2 "
                   f"({drift:+.2f}% from cold). Safe to measure.")
            print(msg)
            if log:
                log.write("\n" + msg + "\n")
        else:
            msg = (f"  NOT settled after {args.max_minutes:.0f} min — still "
                   f"moving. Readings taken now carry a ramp.")
            print(msg)
            if log:
                log.write("\n" + msg + "\n")
    finally:
        if meter:
            meter.close()
        close_browser(browser)
        release_awake(awake)
        if log:
            log.close()

    return 0 if settled_at is not None else 1


if __name__ == "__main__":
    sys.exit(main())
