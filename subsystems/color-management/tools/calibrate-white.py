#!/usr/bin/env python3
"""Drive the LG's white point onto a target using DDC/CI gains and the meter.

The CTM clamp fixes the primaries and leaves white alone by construction (its
row sums are exactly 2^32). White is therefore a separate problem, and it is a
panel problem: the LG is set to its 6500 K preset and measures 7237 K, a ~730 K
factory error, with R/G/B gains sitting at neutral 50/50/50. That is a hardware
miscalibration with the whole correction range still available, so it gets fixed
in the panel rather than in software. Results doc §14.6.4 item 1.

Closed loop: measure white, solve for the per-channel scaling that lands it on
target, write the gains over DDC, measure again. Two or three passes is normal.

Why iterate rather than compute once: nothing published says how this panel maps
a gain value onto a channel's output. The first step assumes the gain acts on
the signal before the panel's ~2.2 transfer curve, which is the usual design,
but the assumption only has to be roughly right. Each pass corrects whatever the
last one got wrong, so a bad exponent costs an extra iteration, not accuracy.

Gains only attenuate: 50 is neutral and above it either clips or does nothing on
most panels. So the solution is normalised to leave the strongest channel at its
current value and pull the other two down. White luminance drops a little as a
result, which is the right direction here anyway (§14.6.1: the LG runs 103 cd/m²
against the Mac's 69.8).

Usage:
    ./calibrate-white.py --dry-run          # measure and report, change nothing
    ./calibrate-white.py                    # target the Mac's measured white
    ./calibrate-white.py --target d65       # target textbook D65 instead
    ./calibrate-white.py --restore          # gains back to 50/50/50

Meter on the glass before you start. Night light is turned off for the duration
and restored on the way out, including on Ctrl-C.
"""

import argparse
import importlib.util
import math
import os
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))


def _load(name, filename):
    """The tools sit flat in one directory with hyphens in their names, which
    import cannot spell. Load by path instead of renaming files that the runbook
    and the results doc both cite."""
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, filename))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


session = _load("session", "run-lg-session.py")
meter_mod = _load("meter_mod", "meter.py")

# Measured on this panel, 2026-08-16, results doc §14.6.2. NOT the EDID values:
# EDID overstates this panel's gamut by 3.3x and using it is what made the first
# clamp over-correct. Gains scale each channel's intensity without moving its
# chromaticity, so these stay valid throughout the calibration.
PANEL_PRIMARIES = [(0.6494, 0.3409), (0.3027, 0.6364), (0.1492, 0.0592)]

# The MacBook's measured white, same meter, same room, same evening
# (measurements/2026-08-16/macbook/, reading 1). Targeting this rather than
# textbook D65 is deliberate: the goal is the pairing, and one instrument seeing
# both panels in one sitting is the only honest link between them. See §15.3.
TARGET_MAC = (0.3149, 0.3383)
TARGET_D65 = (0.3127, 0.3290)

GAIN_VCP = {"r": "16", "g": "18", "b": "1a"}
NEUTRAL = 50

# Assumed exponent from gain value to emitted light. Only the first step depends
# on it; the loop corrects itself afterwards.
GAMMA = 2.2

# Δu'v' at which we stop. 0.002 is roughly a just-noticeable white-point shift
# and is comfortably inside the residual that no-spectral-correction leaves on
# the table anyway (§14.2b), so chasing further would be chasing meter error.
TOLERANCE = 0.002


def uv(XYZ):
    X, Y, Z = XYZ
    d = X + 15 * Y + 3 * Z
    if d <= 0:
        return 0.0, 0.0
    return 4 * X / d, 9 * Y / d


def xy(XYZ):
    s = sum(XYZ)
    return (XYZ[0] / s, XYZ[1] / s) if s > 0 else (0.0, 0.0)


def duv(a, b):
    return math.dist(uv(a), uv(b))


def cct(XYZ):
    """McCamy's approximation. Good to a few K near the locus, which is all this
    is used for: a human-readable label beside the Δu'v' that actually decides."""
    x, y = xy(XYZ)
    if abs(0.1858 - y) < 1e-9:
        return float("nan")
    n = (x - 0.3320) / (0.1858 - y)
    return 449 * n ** 3 + 3525 * n ** 2 + 6823.3 * n + 5520.33


def _inv3(M):
    a, b, c = M[0]
    d, e, f = M[1]
    g, h, i = M[2]
    A, B, C = e * i - f * h, -(d * i - f * g), d * h - e * g
    det = a * A + b * B + c * C
    return [[A / det, -(b * i - c * h) / det, (b * f - c * e) / det],
            [B / det, (a * i - c * g) / det, -(a * f - c * d) / det],
            [C / det, -(a * h - b * g) / det, (a * e - b * d) / det]]


def _mv(M, v):
    return [sum(M[i][k] * v[k] for k in range(3)) for i in range(3)]


def panel_matrix(white_XYZ):
    """Columns are the measured primaries, scaled so drive (1,1,1) reproduces the
    white we just measured. Rebuilt each pass from the CURRENT white, which is
    what lets the loop absorb an inaccurate gain exponent."""
    P = [[x / y for x, y in PANEL_PRIMARIES],
         [1.0, 1.0, 1.0],
         [(1 - x - y) / y for x, y in PANEL_PRIMARIES]]
    s = _mv(_inv3(P), white_XYZ)
    return [[P[i][j] * s[j] for j in range(3)] for i in range(3)]


def solve_scales(white_XYZ, target_xy):
    """Per-channel linear multipliers that move the measured white onto the
    target chromaticity, holding Y. Normalised so the largest is 1.0, because
    gains attenuate only."""
    tx, ty = target_xy
    Y = white_XYZ[1]
    target = [tx / ty * Y, Y, (1 - tx - ty) / ty * Y]
    rgb = _mv(_inv3(panel_matrix(white_XYZ)), target)
    m = max(rgb)
    return [v / m for v in rgb]


def ddc_get(vcp):
    r = subprocess.run(["ddcutil", "getvcp", vcp], capture_output=True, text=True)
    # "VCP code 0x16 (Video gain: Red): current value = 50, max value = 100"
    if "current value" in r.stdout:
        try:
            return int(r.stdout.split("current value =")[1].split(",")[0].strip())
        except (IndexError, ValueError):
            pass
    return None


def ddc_set(vcp, value):
    r = subprocess.run(["ddcutil", "setvcp", vcp, str(value)],
                       capture_output=True, text=True)
    return r.returncode == 0, (r.stderr or r.stdout).strip()


def read_gains():
    return {k: ddc_get(v) for k, v in GAIN_VCP.items()}


def write_gains(gains):
    ok = True
    for k in ("r", "g", "b"):
        good, msg = ddc_set(GAIN_VCP[k], gains[k])
        if not good:
            session.say(f"!! could not set {k} gain: {msg}")
            ok = False
    # The panel needs a moment to latch and settle before the next reading.
    time.sleep(2.0)
    return ok


def report(label, XYZ, target_xy):
    x, y = xy(XYZ)
    tx, ty = target_xy
    tY = XYZ[1]
    tgt = [tx / ty * tY, tY, (1 - tx - ty) / ty * tY]
    d = duv(XYZ, tgt)
    session.say(f"{label}: xy {x:.4f},{y:.4f}  {cct(XYZ):6.0f} K  "
                f"{XYZ[1]:6.2f} cd/m2   du'v' to target {d:.4f}"
                + ("  <-- within tolerance" if d < TOLERANCE else ""))
    return d


def white_page():
    """A single full-bleed white field. Deliberately not patch-display.html:
    that page is a 43-patch sequencer and this loop only ever needs one patch."""
    fd, path = tempfile.mkstemp(suffix=".html", prefix="white-")
    with os.fdopen(fd, "w") as fh:
        fh.write("<!doctype html><meta charset=utf-8><title>white</title>"
                 "<style>html,body{margin:0;height:100%;background:#fff}</style>")
    return path


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--target", choices=("mac", "d65"), default="mac")
    ap.add_argument("--dry-run", action="store_true",
                    help="measure and report; write nothing")
    ap.add_argument("--restore", action="store_true",
                    help="put gains back to 50/50/50 and exit")
    ap.add_argument("--max-passes", type=int, default=4)
    ap.add_argument("--dtype", default="l", help="spotread -y type")
    args = ap.parse_args()

    if args.restore:
        session.say("restoring gains to neutral")
        write_gains({"r": NEUTRAL, "g": NEUTRAL, "b": NEUTRAL})
        session.say(f"gains now {read_gains()}")
        return 0

    target = TARGET_MAC if args.target == "mac" else TARGET_D65
    session.say(f"target white: {target[0]:.4f}, {target[1]:.4f} "
                f"({'MacBook measured 2026-08-16' if args.target == 'mac' else 'D65'})")

    if not session.meter_present():
        session.fail("no meter on USB. Plug the Calibrite in and re-run.")

    start = read_gains()
    if any(v is None for v in start.values()):
        session.fail("could not read R/G/B gains over DDC. Is `ddcutil detect` "
                     "still finding the panel? The I2C bus number is not stable "
                     "across boots (§15.2).")
    session.say(f"starting gains: R {start['r']} G {start['g']} B {start['b']}")

    was = session.nightlight_off()
    page = white_page()
    browser = None
    m = None
    try:
        browser = session.launch_browser("file://" + page)
        time.sleep(2.0)
        log = os.path.join(tempfile.mkdtemp(prefix="calib-"), "spotread-log")
        m = meter_mod.Meter(meter_mod.spotread_argv(os.devnull, args.dtype, "a"), log)
        m.wait_ready()

        XYZ = m.read()
        d = report("start ", XYZ, target)
        if args.dry_run:
            scales = solve_scales(XYZ, target)
            want = {k: max(0, min(100, round(start[k] * s ** (1 / GAMMA))))
                    for k, s in zip(("r", "g", "b"), scales)}
            session.say(f"would set: R {want['r']} G {want['g']} B {want['b']} "
                        "(dry run, nothing written)")
            return 0

        gains = dict(start)
        for i in range(1, args.max_passes + 1):
            if d < TOLERANCE:
                break
            scales = solve_scales(XYZ, target)
            gains = {k: max(0, min(100, round(gains[k] * s ** (1 / GAMMA))))
                     for k, s in zip(("r", "g", "b"), scales)}
            session.say(f"pass {i}: setting R {gains['r']} G {gains['g']} B {gains['b']}")
            write_gains(gains)
            XYZ = m.read()
            d = report(f"pass {i}", XYZ, target)

        session.say("")
        if d < TOLERANCE:
            session.say(f"landed. final gains R {gains['r']} G {gains['g']} "
                        f"B {gains['b']}, du'v' {d:.4f}")
        else:
            session.say(f"stopped after {args.max_passes} passes at du'v' {d:.4f}. "
                        "That is still a large improvement on the 0.0109 it "
                        "started at; run again to refine, or accept it.")
        session.say("These are panel settings. They persist across reboots and "
                    "apply to every input, including the Mac.")
    finally:
        if m:
            m.close()
        if browser:
            session.close_browser(browser)
        os.unlink(page)
        session.nightlight_restore(was)

    return 0


if __name__ == "__main__":
    sys.exit(main())
