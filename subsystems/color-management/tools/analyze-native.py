#!/usr/bin/env python3
"""Native panel against what the clamp renders — is the matrix aimed at the right panel?

    analyze-native.py <clamp-off 43-patch run> [<clamp-on 43-patch run>]

Both runs want the same sitting, the same brightness, the same correction and the warm
layer released, so the only difference between them is the clamp.

Clamp OFF is ground truth for the panel: full-field primaries are drive 1.0, so no
transfer curve is in the path at all. That settles three things (results doc §22):

  1. how far the 2026-08-16 primaries — measured before the spectral correction existed,
     and the input the shipped matrix was derived from — are from the corrected ones;
  2. whether the panel is additive, i.e. whether white equals R+G+B, which decides
     whether a 3x3 can ever be exact here;
  3. with the clamp-on run, how far the pipeline's rendering is from what the matrix
     asked for, by predicting the rendered primaries from the true panel and the
     known CTM.

A large predicted-vs-measured is the pipeline missing its own target. A large
measured-vs-spec with a small predicted-vs-measured is the matrix aimed at the wrong
panel. On 2026-08-23 red and blue were the second and green was neither — see §22.
"""

import sys
from pathlib import Path


# Read from the patch, never copied: a copy of these went stale the first time the
# matrix was re-derived, and a stale matrix in a "what it renders today" column looks
# exactly like a measurement.
sys.path.insert(0, str(Path(__file__).resolve().parent))
from clamp_constants import MATRIX as LIVE_CTM  # noqa: E402
OLD = {"R": (0.6494, 0.3409), "G": (0.3027, 0.6364), "B": (0.1492, 0.0592)}
SPEC = {"R": (0.6400, 0.3300), "G": (0.3000, 0.6000), "B": (0.1500, 0.0600),
        "C": (0.2247, 0.3288), "M": (0.3209, 0.1542), "Y": (0.4193, 0.5052)}
IDX = {"W": 1, "R": 2, "G": 3, "B": 4, "C": 5, "M": 6, "Y": 7, "K": 8}
DRIVE = {"R": (1, 0, 0), "G": (0, 1, 0), "B": (0, 0, 1),
         "C": (0, 1, 1), "M": (1, 0, 1), "Y": (1, 1, 0), "W": (1, 1, 1)}


def mulv(A, v):
    return [sum(A[i][k] * v[k] for k in range(3)) for i in range(3)]


def xy(v):
    s = sum(v)
    return (v[0] / s, v[1] / s) if s else (0.0, 0.0)


def dxy(a, b):
    return ((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2) ** 0.5


def load(path):
    raw = {}
    for line in Path(path).read_text().splitlines():
        p = line.split("\t")
        if len(p) >= 4 and p[0].strip().isdigit():
            raw[int(p[0])] = [float(x) for x in p[1:4]]
    missing = [n for n, i in IDX.items() if i not in raw]
    if missing:
        sys.exit(f"{path}: missing {missing} — is this a 43-patch sRGB run?")
    k = raw[IDX["K"]]
    return {n: [raw[i][j] - k[j] for j in range(3)] for n, i in IDX.items()}


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("-")]
    if not args:
        sys.exit(__doc__)
    off = load(args[0])
    CTM = LIVE_CTM
    # The hardware cannot emit negative light and cannot exceed full drive.
    clip = lambda v: [min(1.0, max(0.0, x)) for x in v]  # noqa: E731

    print("\n  === 1. the panel's own primaries, nothing in the path ===")
    print(f"  {'':5s} {'measured':>17s} {'08-16 uncorrected':>19s}   d_xy")
    for k in "RGB":
        now = xy(off[k])
        print(f"  {k:5s} {now[0]:8.4f},{now[1]:7.4f} {OLD[k][0]:10.4f},"
              f"{OLD[k][1]:7.4f}   {dxy(now, OLD[k]):.4f}")
    print("  The shipped matrix was derived from the right-hand column.")

    print("\n  === 2. additivity: does white equal R+G+B? ===")
    s = [off["R"][i] + off["G"][i] + off["B"][i] for i in range(3)]
    w = off["W"]
    print(f"  sum R+G+B  {xy(s)[0]:.4f}, {xy(s)[1]:.4f}   Y {s[1]:7.3f}")
    print(f"  white      {xy(w)[0]:.4f}, {xy(w)[1]:.4f}   Y {w[1]:7.3f}")
    print(f"  d_xy {dxy(xy(s), xy(w)):.4f}, luminance sum/white {s[1] / w[1]:.4f}")
    print("  Note what this does NOT test: every channel here is at 0 or full. A dim")
    print("  channel beside a bright one is a different question, and on this panel a")
    print("  different answer — analyze-crosstalk.py, results doc §22.")

    M = [[off["R"][i], off["G"][i], off["B"][i]] for i in range(3)]

    if len(args) > 1:
        on = load(args[1])
        print("\n  === 3. what the clamp should render vs what it does ===")
        print(f"  {'':5s} {'predicted':>17s} {'measured':>17s} {'spec':>17s}"
              f"   pred-meas")
        for k in ("R", "G", "B", "C", "M", "Y", "W"):
            pred = xy(mulv(M, clip(mulv(CTM, DRIVE[k]))))
            meas = xy(on[k])
            sp = SPEC.get(k)
            col = f"{sp[0]:8.4f},{sp[1]:7.4f}" if sp else " " * 17
            print(f"  {k:5s} {pred[0]:8.4f},{pred[1]:7.4f} {meas[0]:8.4f},"
                  f"{meas[1]:7.4f} {col}   {dxy(pred, meas):.4f}")

    # Section 4 used to re-derive the matrix here, with its own construction — one that
    # does NOT reproduce the shipped constants (it normalises rows instead of scaling both
    # sides onto the panel's measured white). Two tools deriving "the matrix" two ways is
    # how you get two answers and trust the wrong one, so the derivation lives in exactly
    # one place now.
    print("\n  To re-derive the matrix from this session:")
    print(f"    ./derive-matrix.py {args[0]} --rust")
    print("  It self-checks against the shipped constants before it will derive.\n")


if __name__ == "__main__":
    main()
