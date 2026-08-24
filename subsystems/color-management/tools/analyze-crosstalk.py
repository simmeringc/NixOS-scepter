#!/usr/bin/env python3
"""Score a crosstalk-set run: is a dim channel worth the same light beside a bright one?

    analyze-crosstalk.py <run.txt> [<clamp-on 43-patch run.txt>]

Why this set exists (results doc §22). The clamp desaturates sRGB green by adding red
at linear 0.0270 and blue at 0.0344. Measured 2026-08-23, only ~68% of both arrives,
which is the whole of the remaining green error. Two facts make that strange:

  - the clamp hits its RED and BLUE targets to 0.0007, and
  - the gray ramp drives the same channels to the same levels and stays neutral to
    0.002 Δu'v' — so those channels are not simply short at those levels.

The one thing different about the green patch is that green sits at FULL scale while
red and blue are dim. This set measures each dim channel alone and again beside full
green, so subtraction gives its contribution in both states. If the two agree, the
panel is innocent and the loss is in the KMS pipeline; if they differ, no 3x3 plus
per-channel 1-D curves can fix green, because the error depends on the other channels.

The last patch is exactly what the panel is handed for sRGB green under the clamp, so
handing it the same codes with the clamp OFF and comparing against the clamp-on reading
separates the panel from everything upstream of it.
"""

import os
import sys
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from analyze import crosstalk_patches  # noqa: E402  (one patch-order source)

WHITE, BLACK, R_ALONE, G_ALONE, R_PLUS_G = 1, 2, 3, 4, 5
B_ALONE, G_PLUS_B, TRIPLE, BLACK2, WHITE2 = 6, 7, 8, 9, 10


def read(path):
    out = {}
    for line in Path(path).read_text().splitlines():
        p = line.split("\t")
        if len(p) >= 4 and p[0].strip().isdigit():
            out[int(p[0])] = [float(v) for v in p[1:4]]
    return out


def sub(a, b):
    return [a[i] - b[i] for i in range(3)]


def xy(v):
    s = sum(v)
    return (v[0] / s, v[1] / s) if s else (0.0, 0.0)


def dxy(a, b):
    return ((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2) ** 0.5


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("-")]
    if not args:
        sys.exit(__doc__)
    r = read(args[0])
    need = [i for i in range(1, WHITE2 + 1) if i not in r]
    if need:
        sys.exit(f"{args[0]}: missing readings {need} — is this a crosstalk run?")

    names = [p[3] for p in crosstalk_patches()]
    k = r[BLACK]
    print(f"\n=== {Path(args[0]).name} ===")
    print(f"  white {r[WHITE][1]:.3f} cd/m2, black {k[1]:.4f} cd/m2")
    print(f"  drift across the run: white {abs(r[WHITE2][1] - r[WHITE][1]) / r[WHITE][1] * 100:.2f}%, "
          f"black {abs(r[BLACK2][1] - k[1]) / k[1] * 100:.2f}%")
    print(f"\n  {'patch':22s} {'X':>9s} {'Y':>9s} {'Z':>9s}")
    for i, n in enumerate(names, start=1):
        print(f"  {n:22s} {r[i][0]:9.4f} {r[i][1]:9.4f} {r[i][2]:9.4f}")

    print("\n  === each dim channel, alone vs beside full green ===")
    print("  Contribution beside green = (pair - green alone). Black cancels in that")
    print("  subtraction; the alone readings are black-subtracted to match.")
    print(f"\n  {'':6s} {'state':16s} {'X':>8s} {'Y':>8s} {'Z':>8s}   {'xy':>15s}")
    worst = 0.0
    for ch, alone_i, pair_i in (("R", R_ALONE, R_PLUS_G), ("B", B_ALONE, G_PLUS_B)):
        alone = sub(r[alone_i], k)
        beside = sub(r[pair_i], r[G_ALONE])
        for label, v in (("alone", alone), ("beside G255", beside)):
            c = xy(v)
            print(f"  {ch if label == 'alone' else '':6s} {label:16s} {v[0]:8.4f} "
                  f"{v[1]:8.4f} {v[2]:8.4f}   {c[0]:.4f},{c[1]:.4f}")
        ratio = beside[1] / alone[1] if alone[1] else float("nan")
        d = dxy(xy(beside), xy(alone))
        worst = max(worst, abs(1 - ratio))
        print(f"  {'':6s} {'ratio beside/alone':16s} {ratio:8.4f} "
              f"           d_xy {d:.4f}")
        print()

    print(f"  Largest luminance discrepancy {worst * 100:.1f}%.")
    print("  Under ~2% means the panel is channel-independent here and the missing")
    print("  light is upstream, in the CTM/LUT hardware. Anything like the ~32%")
    print("  shortfall the clamp shows means the panel itself is the cause.\n")

    print("  === the triple, which is what the clamp hands the panel for sRGB green ===")
    triple = sub(r[TRIPLE], k)
    predicted = [sub(r[G_ALONE], k)[i] + sub(r[R_ALONE], k)[i]
                 + sub(r[B_ALONE], k)[i] for i in range(3)]
    print(f"  measured   {triple[0]:9.4f} {triple[1]:9.4f} {triple[2]:9.4f}   "
          f"{xy(triple)[0]:.4f},{xy(triple)[1]:.4f}")
    print(f"  sum of the three alone     "
          f"{predicted[1]:9.4f}          {xy(predicted)[0]:.4f},{xy(predicted)[1]:.4f}")
    print(f"  d_xy {dxy(xy(triple), xy(predicted)):.4f}, luminance ratio "
          f"{triple[1] / predicted[1]:.4f}")

    if len(args) > 1:
        on = read(args[1])
        clamp_green = sub(on[3], on[8])          # sRGB set: 3 = green, 8 = black
        print(f"\n  === same codes, clamp OFF, against the clamp-ON green ===")
        print(f"  clamp off (this run)  {xy(triple)[0]:.4f},{xy(triple)[1]:.4f}")
        print(f"  clamp on  ({Path(args[1]).name})  "
              f"{xy(clamp_green)[0]:.4f},{xy(clamp_green)[1]:.4f}")
        print(f"  d_xy {dxy(xy(triple), xy(clamp_green)):.4f}")
        print("  These are the same photons if the pipeline delivers what it asks for.")
        print("  A large gap indicts the CTM/LUT hardware; a small one indicts the panel")
        print("  and means the shortfall is real light the panel never made.")


if __name__ == "__main__":
    main()
