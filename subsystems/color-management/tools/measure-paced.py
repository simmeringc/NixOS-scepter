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

    print(f"\n  {len(order)} patches, set '{args.set}', {args.settle}s settle.")
    print(f"  Log: {out}\n")
    print(f"  Put the page on patch 1 of {len(order)} ({names[order[0]]}) and")
    input("  press Enter here to start. ")

    meter = Meter(spotread_argv(out, args.dtype, args.avg, args.ccss),
                  out + ".spotread-log")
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
                break
            if n > 1:
                print(f"  [{n:>3}/{len(order)}]  {names[i]:<24} -> SPACE on the display")
            else:
                print(f"  [{n:>3}/{len(order)}]  {names[i]:<24} -> already showing")
            left = args.settle
            while left > 0 and not interrupted:
                print(f"\r        reading in {left:.0f}... ", end="", flush=True)
                time.sleep(min(1.0, left))
                left -= 1.0
            if interrupted:
                break
            xyz = meter.read()
            done += 1
            print(f"\r        XYZ {xyz[0]:9.4f} {xyz[1]:9.4f} {xyz[2]:9.4f}   ")
    except Exception as exc:
        print(f"\n  ERROR: {exc}")
    finally:
        if interrupted:
            print("\n  Interrupted. Closing the instrument so the log is kept.")
        meter.close()

    print(f"\n  {done} readings written to {out}")
    if done != len(order):
        print(f"  !! expected {len(order)} — log is short, say so in NOTES.md")


if __name__ == "__main__":
    main()
