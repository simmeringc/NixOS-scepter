#!/usr/bin/env python3
"""Score a shadow-set run, and diff the two transfer curves against each other.

Usage:
    analyze-shadow.py <run.txt>                  # one arm
    analyze-shadow.py <srgb-arm.txt> <measured-arm.txt>   # the comparison

The shadow set (patch-display.html shadowSet) is white, black, a fine gray ramp
over codes 8..64, then white again. It exists because the 43-patch set cannot see
what the measured-response LUTs change: every ColorChecker patch sits above code
52, where the sRGB curve and the panel's own agree within 3%.

What moves below that is the ratio between channels, which is the white point, so
the number here is delta u'v' from the run's own white at each step.

EVERY chromaticity here is BLACK-SUBTRACTED, and that is not a detail. This panel
leaks 0.1409 cd/m2 at black and the leak is BLUISH, while the shipped pipeline is
blue-DEFICIENT in the signal down here. The two accidentally cancel, so raw
composite chromaticity makes the shipped curve look BETTER than the fix at the
lowest codes while the emitted signal is in fact further off neutral. Subtracting
black measures the signal the pipeline controls; not subtracting it measures a
coincidence. Same lesson as section 16.3's gamma correction, one axis over.

Prediction this is meant to falsify (results doc section 19.6): black-subtracted,
the `measured` arm holds neutral across the whole ramp while the `srgb` arm drifts
warm below code 48, reaching roughly -15% blue by code 16.

Luminance: the G channel is untouched at every level by construction, but total Y
rises about 1% in deep shadow because the deficient R and B are restored. A Y ratio
far from that is a sign something other than the transfer curve moved.
"""

import math
import os
import sys
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from analyze import SHADOW as SHADOW_STEPS  # noqa: E402  (one patch-order source)

WHITE, BLACK, FIRST_STEP = 1, 2, 3
WHITE_REPEAT = FIRST_STEP + len(SHADOW_STEPS)


def read_session(path):
    out = {}
    for line in Path(path).read_text().splitlines():
        parts = line.split("\t")
        if len(parts) < 4 or not parts[0].strip().isdigit():
            continue
        out[int(parts[0])] = tuple(float(p) for p in parts[1:4])
    return out


def xy(v):
    total = sum(v)
    return (v[0] / total, v[1] / total) if total else (0.0, 0.0)


def uv(x, y):
    d = -2.0 * x + 12.0 * y + 3.0
    return (4.0 * x / d, 9.0 * y / d) if d else (0.0, 0.0)


def duv(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def arm(path):
    """[(code, Y, (u',v'), duv_from_white)], plus the white and its repeatability.

    Chromaticities are black-subtracted (see the module docstring): the emitted
    signal is what the pipeline controls, and the leak is additive and is not.
    """
    r = read_session(path)
    missing = [i for i in range(1, WHITE_REPEAT + 1) if i not in r]
    if missing:
        sys.exit(f"{path}: missing readings {missing} — is this a shadow-set run?")
    k = r[BLACK]
    sub = lambda v: tuple(v[j] - k[j] for j in range(3))  # noqa: E731
    w = r[WHITE]
    wuv = uv(*xy(sub(w)))
    rows = []
    for i, code in enumerate(SHADOW_STEPS):
        v = r[FIRST_STEP + i]
        cuv = uv(*xy(sub(v)))
        rows.append((code, v[1], cuv, duv(cuv, wuv)))
    rep = abs(r[WHITE_REPEAT][1] - w[1]) / w[1] if w[1] else float("nan")
    return rows, w, rep, r[BLACK]


def show(path):
    rows, w, rep, black = arm(path)
    print(f"\n=== {Path(path).name} ===")
    print(f"  white {w[1]:.3f} cd/m2, black {black[1]:.4f} cd/m2, "
          f"contrast {w[1] / black[1]:.0f}:1")
    print(f"  white repeatability across the run: {rep * 100:.2f}%")
    print("\n  code       Y      u'        v'      d u'v' from white")
    for code, y, cuv, d in rows:
        flag = "  <-- off neutral" if d > 0.004 else ""
        print(f"  {code:4d}  {y:8.4f}  {cuv[0]:.5f}  {cuv[1]:.5f}   {d:.4f}{flag}")
    worst = max(rows, key=lambda t: t[3])
    print(f"\n  worst: code {worst[0]} at d u'v' {worst[3]:.4f}")
    return rows


def compare(a_path, b_path):
    a, wa, _, _ = arm(a_path)
    b, wb, _, _ = arm(b_path)
    print(f"\n=== {Path(a_path).name}  vs  {Path(b_path).name} ===")
    print("  Both arms must come from ONE session on ONE panel state, with only")
    print("  ~/.config/niri/srgb-clamp-response changed between them.")
    print(f"\n  white luminance drift between arms: "
          f"{abs(wb[1] - wa[1]) / wa[1] * 100:.2f}%  (should be ~0)")
    print("\n  code   d u'v' A   d u'v' B    improvement    Y ratio B/A")
    better = 0
    for (code, ya, _, da), (_, yb, _, db) in zip(a, b):
        mark = ""
        if db < da - 0.0005:
            better += 1
            mark = "  better"
        elif db > da + 0.0005:
            mark = "  WORSE"
        print(f"  {code:4d}    {da:.4f}     {db:.4f}    {da - db:+.4f}"
              f"      {yb / ya if ya else float('nan'):.4f}{mark}")
    print(f"\n  steps improved: {better}/{len(a)}")
    print("  Total Y is expected to rise ~1% at the darkest steps (the deficient R")
    print("  and B are restored) and to be flat by code 64. Far from that means")
    print("  something other than the transfer curve moved.")


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("-")]
    if len(args) == 1:
        show(args[0])
    elif len(args) == 2:
        show(args[0])
        show(args[1])
        compare(args[0], args[1])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
