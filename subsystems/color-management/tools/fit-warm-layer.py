#!/usr/bin/env python3
"""Re-fit the warm layer's multipliers so the lived white lands on its reference again.

The warm layer is what the screen actually looks like in the evening, and it is the last
thing in this project still carrying numbers fitted against a panel that no longer exists:
R 1.0000 / G 0.7013 / B 0.4337 were solved on 2026-08-21, before the monitor moved to Custom
picture mode and before the matrix was re-derived twice. Measured 2026-08-25 the lived white
sits d_xy 0.0093 from the MacBook reading it was fitted to match, against 0.0004 when it was
new.

Fitted on glass rather than modelled, because the composition is not worth modelling: the
multipliers scale the ENCODED signal, that signal has already been through the clamp's CTM
and its response LUT, and the panel decodes it with a curve of its own. A measured Jacobian
sidesteps all of it — perturb each multiplier, see where white goes, solve, step, verify.

Red is pinned at 1.0. The multipliers only attenuate (0.05-1.0), so one channel has to stay
at the top or the whole layer just dims; red is the one the warm direction wants most of.

Divergence guard, which this project has needed before: every step is measured, the best
point so far is kept, and a step that makes things worse is halved rather than followed. The
tool restores the best measured multipliers on the way out, including on Ctrl-C.

    ./fit-warm-layer.py --ccss <file> [--target x,y] [--log <dir>/81-warm-fit.txt]
"""

import argparse
import importlib.util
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

launch_browser = _session.launch_browser
close_browser = _session.close_browser
meter_present = _session.meter_present
warmth_engine = _session.warmth_engine
keep_awake = _session.keep_awake
release_awake = _session.release_awake
locked = _session.locked

WHITE_HTML = """<!doctype html><meta charset="utf-8"><title>warm fit</title>
<style>html,body{margin:0;height:100%;background:#fff}</style>
"""

# The MacBook's lived white (True Tone + f.lux), measured through the corrected meter and
# recorded in results doc section 21.
#
# This was written as "the Mac has been sold; this reading is the reference". It has not
# been sold — it answers on the LAN in under a millisecond (checked 2026-08-26). The whole
# project has been treating one 2026-08-16 reading as irreplaceable since 2026-08-15, and
# it is replaceable: re-measure the Mac rather than defending this number.
MAC_LIVED = (0.4557, 0.4108)

LO, HI = 0.05, 1.0


def xy(v):
    s = sum(v)
    return (v[0] / s, v[1] / s) if s else (0.0, 0.0)


def dxy(a, b):
    return ((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2) ** 0.5


def current_multipliers():
    r = subprocess.run(["device-manager", "warmth", "--json"],
                       capture_output=True, text=True)
    if r.returncode != 0:
        return None
    import json
    m = json.loads(r.stdout).get("multipliers") or {}
    try:
        return (float(m["red"]), float(m["green"]), float(m["blue"]))
    except (KeyError, ValueError):
        return None


def apply_multipliers(m):
    subprocess.run(["device-manager", "warmth-set",
                    f"{m[0]:.4f}", f"{m[1]:.4f}", f"{m[2]:.4f}"], capture_output=True)
    subprocess.run(["device-manager", "warmth-engine", "gamma-hold"], capture_output=True)
    for _ in range(40):
        time.sleep(0.25)
        if warmth_engine() == "gamma-hold":
            break
    time.sleep(0.6)   # let the ramp land before the meter integrates


def clamp(v):
    return max(LO, min(HI, v))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ccss")
    ap.add_argument("-y", dest="dtype", default="l")
    ap.add_argument("--target", default=None, help="x,y (default the Mac's lived white)")
    ap.add_argument("--step", type=float, default=0.03,
                    help="multiplier perturbation for the Jacobian")
    ap.add_argument("--iters", type=int, default=4)
    ap.add_argument("--tol", type=float, default=0.0010,
                    help="stop once the lived white is this close")
    ap.add_argument("--log")
    args = ap.parse_args()
    sys.stdout.reconfigure(line_buffering=True)

    target = tuple(float(v) for v in args.target.split(",")) if args.target else MAC_LIVED

    if not meter_present():
        sys.exit("no i1Display3 on USB.")
    if locked():
        sys.exit("the session is LOCKED; the meter would read the lock screen.")

    start = current_multipliers()
    if not start:
        sys.exit("could not read the current multipliers from device-manager.")
    print(f"  starting multipliers R {start[0]:.4f} G {start[1]:.4f} B {start[2]:.4f}")
    print(f"  target {target[0]:.4f}, {target[1]:.4f}\n")

    html = os.path.join(tempfile.mkdtemp(prefix="warmfit-"), "white.html")
    with open(html, "w") as fh:
        fh.write(WHITE_HTML)

    interrupted = []
    signal.signal(signal.SIGINT, lambda *_: interrupted.append(True))

    browser = meter = awake = None
    log = open(args.log, "w") if args.log else None
    best = (None, float("inf"), None)      # multipliers, error, xy
    try:
        awake = keep_awake()
        browser = launch_browser("file://" + html)
        time.sleep(2.0)
        out = tempfile.mktemp(prefix="warmfit-spotread-", suffix=".txt")
        meter = Meter(spotread_argv(out, args.dtype, "a", args.ccss), out + ".log")
        meter.wait_ready()

        def emit(s):
            print(s)
            if log:
                log.write(s + "\n")
                log.flush()

        def probe(m, label):
            apply_multipliers(m)
            p = xy(meter.read())
            e = dxy(p, target)
            emit(f"  {label:22} G {m[1]:.4f} B {m[2]:.4f}   "
                 f"{p[0]:.4f},{p[1]:.4f}   d_xy {e:.4f}")
            nonlocal best
            if e < best[1]:
                best = (m, e, p)
            return p, e

        emit(f"# warm-layer fit, target {target[0]:.4f},{target[1]:.4f}\n")
        m = start
        p0, e0 = probe(m, "as it stands")

        for it in range(args.iters):
            if interrupted or e0 <= args.tol:
                break
            emit(f"\n  --- iteration {it + 1} ---")
            # Measured Jacobian: how (x, y) move per unit of each multiplier.
            mg = (m[0], clamp(m[1] + args.step), m[2])
            pg, _ = probe(mg, "probe green")
            mb = (m[0], m[1], clamp(m[2] + args.step))
            pb, _ = probe(mb, "probe blue")

            dg = ((pg[0] - p0[0]) / (mg[1] - m[1]), (pg[1] - p0[1]) / (mg[1] - m[1]))
            db = ((pb[0] - p0[0]) / (mb[2] - m[2]), (pb[1] - p0[1]) / (mb[2] - m[2]))
            det = dg[0] * db[1] - dg[1] * db[0]
            if abs(det) < 1e-9:
                emit("  the Jacobian is singular; the two multipliers move white the "
                     "same way here. Stopping.")
                break
            rx, ry = target[0] - p0[0], target[1] - p0[1]
            d_g = (rx * db[1] - ry * db[0]) / det
            d_b = (dg[0] * ry - dg[1] * rx) / det

            scale = 1.0
            for _ in range(4):
                cand = (m[0], clamp(m[1] + d_g * scale), clamp(m[2] + d_b * scale))
                if cand[1:] == m[1:]:
                    emit("  the step is pinned at a multiplier limit; stopping.")
                    scale = 0
                    break
                p1, e1 = probe(cand, f"step x{scale:.2f}")
                if e1 < e0:
                    m, p0, e0 = cand, p1, e1
                    break
                emit(f"    worse than {e0:.4f}; halving the step")
                scale /= 2
            if scale == 0:
                break
        emit("")
    finally:
        if meter:
            meter.close()
        close_browser(browser)
        release_awake(awake)

    def report(s):
        print(s)
        if log:
            log.write(s + "\n")

    if best[0] is None:
        report("  nothing measured; multipliers untouched.")
        apply_multipliers(start)
    else:
        report(f"  === best measured ===")
        report(f"    R {best[0][0]:.4f}  G {best[0][1]:.4f}  B {best[0][2]:.4f}")
        report(f"    lived white {best[2][0]:.4f}, {best[2][1]:.4f}   "
               f"d_xy {best[1]:.4f} from target")
        report(f"    was R {start[0]:.4f} G {start[1]:.4f} B {start[2]:.4f}")
        apply_multipliers(best[0])
        report("    applied. This is a RUNTIME change; to keep it across a rebuild it has "
               "to go\n    into the warm-layer module's reference values.")
    if log:
        log.close()


if __name__ == "__main__":
    main()
