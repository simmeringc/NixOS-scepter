#!/usr/bin/env python3
"""The brightness ladder and the warm layer's lived white, on one white field.

Two things in this project are quoted in cd/m2 from a session that predates the monitor's
picture-mode change, and both drive decisions:

  the ladder     OSD 18 = 69.9, 20 = 74.4, 21 = 77.4, 32 = 100.9 (results doc section 18).
                 The mode coupling picks OSD 21 for warm and 18 for clean FROM these
                 numbers, so if they moved, the coupling is aimed at the wrong targets.
  the warm layer Multipliers fitted to land the lived white on the MacBook's lived white,
                 measured once on 2026-08-16. That reading is NOT the only reference left:
                 the Mac is still here and answers on the LAN (checked 2026-08-26). Prefer
                 re-measuring it to defending a stored number.

Both are measured here in a single sitting on one panel state, which is the only way the
transmission figure (lived / clean at the same OSD) means anything.

Brightness is written over DDC, which is the ONE colour-adjacent VCP this panel accepts —
0x10 commits, everything else fails DDCRC_VERIFY and corrupts the panel until a modeset
(results doc section 17.6). Each step is read TWICE, because changing the backlight changes
how much heat the panel is making and the luminance keeps moving after the value commits;
two readings show whether the settle was long enough instead of assuming it was.

    ./measure-ladder.py --ccss <file> --log <dir>/80-ladder.txt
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

_spec = importlib.util.spec_from_file_location(
    "run_lg_session", HERE / "run-lg-session.py")
_session = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_session)

launch_browser = _session.launch_browser
close_browser = _session.close_browser
meter_present = _session.meter_present
warmth_engine = _session.warmth_engine
keep_awake = _session.keep_awake
release_awake = _session.release_awake
locked = _session.locked

WHITE_HTML = """<!doctype html><meta charset="utf-8"><title>ladder</title>
<style>html,body{margin:0;height:100%;background:#fff}</style>
"""

# The MacBook's lived white, measured 2026-08-16 through the corrected meter and recorded
# in results doc section 21. The Mac is gone; this number is the reference now.
MAC_LIVED = (0.4557, 0.4108)


def xy(X, Y, Z):
    s = X + Y + Z
    return (X / s, Y / s) if s > 0 else (0.0, 0.0)


def set_brightness(value):
    r = subprocess.run(["ddcutil", "setvcp", "0x10", str(value)],
                       capture_output=True, text=True, timeout=60)
    return r.returncode == 0


def read_brightness():
    try:
        r = subprocess.run(["ddcutil", "getvcp", "0x10"], capture_output=True,
                           text=True, timeout=60)
        for tok in r.stdout.replace(",", " ").split():
            if tok.isdigit():
                return int(tok)
    except Exception:
        pass
    return None


def current_multipliers():
    """What gamma-hold is holding right now, as floats."""
    import json
    r = subprocess.run(["device-manager", "warmth", "--json"],
                       capture_output=True, text=True)
    if r.returncode != 0:
        return None
    m = json.loads(r.stdout).get("multipliers") or {}
    try:
        return (float(m["red"]), float(m["green"]), float(m["blue"]))
    except (KeyError, ValueError):
        return None


def warmth_set(engine, r=None, g=None, b=None):
    """Set the engine, and the multipliers WITH it when re-acquiring.

    `warmth-engine off` discards whatever multipliers were set at runtime and
    `gamma-hold` reloads the module's reference values, so releasing the layer and
    taking it back does not restore what was there — it silently substitutes the
    defaults. This measured a freshly fitted white as the old one before it was
    caught, which is the whole reason the caller now passes the values back in.
    """
    if engine == "off":
        subprocess.run(["device-manager", "warmth-engine", "off"],
                       capture_output=True)
    else:
        if r is not None:
            subprocess.run(["device-manager", "warmth-set", str(r), str(g), str(b)],
                           capture_output=True)
        subprocess.run(["device-manager", "warmth-engine", engine],
                       capture_output=True)
    for _ in range(40):
        time.sleep(0.25)
        now = warmth_engine()
        if (engine == "off" and now in (None, "off")) or \
           (engine != "off" and now == engine):
            return True
    return False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ccss")
    ap.add_argument("-y", dest="dtype", default="l")
    ap.add_argument("--steps", default="18,20,21,32",
                    help="OSD brightness values for the ladder (default the ones the "
                         "mode coupling was built on)")
    ap.add_argument("--lived", type=int, default=21,
                    help="OSD value the warm mode uses (default 21)")
    ap.add_argument("--settle", type=float, default=20.0,
                    help="seconds after a brightness change before reading")
    ap.add_argument("--log")
    args = ap.parse_args()

    sys.stdout.reconfigure(line_buffering=True)

    if not meter_present():
        sys.exit("no i1Display3 on USB.")
    if locked():
        sys.exit("the session is LOCKED; the meter would read the lock screen.")

    steps = [int(v) for v in args.steps.split(",")]
    started_at = read_brightness()
    was_warm = warmth_engine()
    held = current_multipliers()
    print(f"  brightness starts at {started_at}, warm layer {was_warm}")
    if held:
        print(f"  multipliers held: R {held[0]:.4f} G {held[1]:.4f} B {held[2]:.4f}"
              f"  (restored explicitly after the release, not assumed)")

    html = os.path.join(tempfile.mkdtemp(prefix="ladder-"), "white.html")
    with open(html, "w") as fh:
        fh.write(WHITE_HTML)

    interrupted = []
    signal.signal(signal.SIGINT, lambda *_: interrupted.append(True))

    browser = meter = awake = None
    log = open(args.log, "w") if args.log else None
    clean, lived = {}, {}
    try:
        awake = keep_awake()
        browser = launch_browser("file://" + html)
        time.sleep(2.0)
        out = tempfile.mktemp(prefix="ladder-spotread-", suffix=".txt")
        meter = Meter(spotread_argv(out, args.dtype, "a", args.ccss), out + ".log")
        meter.wait_ready()

        def emit(line):
            print(line)
            if log:
                log.write(line + "\n")
                log.flush()

        def measure(label, store, osd):
            if not set_brightness(osd):
                emit(f"  !! DDC write failed at OSD {osd}; skipping")
                return
            time.sleep(args.settle)
            a = meter.read()
            b = meter.read()
            drift = (b[1] / a[1] - 1.0) * 100.0 if a[1] else 0.0
            x, y = xy(*b)
            store[osd] = (b, drift)
            emit(f"  {label:6} OSD {osd:3}   {b[1]:8.2f} cd/m2   "
                 f"{x:.4f},{y:.4f}   settle drift {drift:+.2f}%")

        emit(f"# ladder, settle {args.settle:.0f}s, two readings per step\n")
        emit("  === clean: the warm layer released ===")
        if not warmth_set("off"):
            emit("  !! the warm layer would not release; these are NOT clean")
        for osd in steps:
            if interrupted:
                break
            measure("clean", clean, osd)

        emit("\n  === lived: the warm layer as it runs day to day ===")
        if not interrupted:
            if not warmth_set("gamma-hold", *(held or (None, None, None))):
                emit("  !! gamma-hold would not take")
            for osd in sorted({args.lived, *steps}):
                if interrupted:
                    break
                measure("lived", lived, osd)
    finally:
        if meter:
            meter.close()
        close_browser(browser)
        release_awake(awake)

    # --- what any of it means -------------------------------------------------
    def report(line):
        print(line)
        if log:
            log.write(line + "\n")

    report("")
    if clean and lived:
        report("  === warm-layer transmission, same OSD, same sitting ===")
        for osd in sorted(set(clean) & set(lived)):
            t = lived[osd][0][1] / clean[osd][0][1]
            report(f"    OSD {osd:3}   {clean[osd][0][1]:7.2f} -> "
                   f"{lived[osd][0][1]:7.2f} cd/m2   transmission {t:.4f}")

    if args.lived in lived:
        lx, ly = xy(*lived[args.lived][0])
        d = ((lx - MAC_LIVED[0]) ** 2 + (ly - MAC_LIVED[1]) ** 2) ** 0.5
        report(f"\n  === the lived white, which is what the warm layer is FOR ===")
        report(f"    measured  {lx:.4f}, {ly:.4f}   at OSD {args.lived}")
        report(f"    reference {MAC_LIVED[0]:.4f}, {MAC_LIVED[1]:.4f}   "
               f"(the Mac's lived white)")
        report(f"    d_xy {d:.4f}")
        report("    -> " + ("no re-fit needed; this is at or inside the meter's own "
                            "resolution" if d < 0.0015 else
                            "worth re-fitting: the multipliers no longer land where "
                            "they were fitted to land"))

    if clean:
        report("\n  === the ladder, against results doc section 18 ===")
        old = {18: 69.9, 20: 74.4, 21: 77.4, 32: 100.9}
        for osd in sorted(clean):
            now = clean[osd][0][1]
            if osd in old:
                report(f"    OSD {osd:3}   {now:7.2f} cd/m2   was {old[osd]:6.1f}   "
                       f"{(now / old[osd] - 1) * 100:+.1f}%")
            else:
                report(f"    OSD {osd:3}   {now:7.2f} cd/m2   (not in section 18)")

    if started_at is not None:
        set_brightness(started_at)
        report(f"\n  brightness back to {started_at}")
    if log:
        log.close()


if __name__ == "__main__":
    main()
