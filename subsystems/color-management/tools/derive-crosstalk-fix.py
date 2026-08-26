#!/usr/bin/env python3
"""Can the CTM absorb the panel's channel crosstalk, and what does it cost elsewhere?

Measured 2026-08-25: beside full green this panel emits only ~0.79 of the red and ~0.91
of the blue that the same drive produces alone, so the clamp's desaturation of green
arrives short and green renders oversaturated. The obvious fix is to ask for more — divide
the green column's off-diagonals by the ratios — and the obvious fix has a catch worth
computing before anyone spends a rebuild on it.

The catch: a CTM is one 3x3 for every pixel. The green column is not "the correction for
green", it is the coefficient on the green INPUT, and white has green at full too. At white
all three channels are at full drive, where this panel measured additive to d_xy 0.0009 —
so there is no crosstalk to compensate there, and any boost put into the green column is
delivered in full and pushes white off D65.

Three ways out, all scored here against the same panel:

  leave        ship what is live now.
  refold       boost the green column, then re-solve the white fold. The fold rescales
               whole rows, which scales the boost back down, so the green fix is partly
               undone -- how much is the question.
  diagonal     boost the green column and take the same amount off each row's own
               diagonal, holding every row sum fixed. White cannot move at all. Red and
               blue pay instead, because their columns are what changed.

    ./derive-crosstalk-fix.py <crosstalk run> <clamp-off 43-patch for the panel>
"""

import argparse
import importlib.util
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

from clamp_constants import MATRIX  # noqa: E402
import analyze as _analyze  # noqa: E402

_spec = importlib.util.spec_from_file_location("derive_matrix", HERE / "derive-matrix.py")
_dm = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_dm)

load, panel_matrix, xy, mulv = _dm.load, _dm.panel_matrix, _dm.xy, _dm.mulv
solve_scales, SRGB_PRIM, D65 = _dm.solve_scales, _dm.SRGB_PRIM, _dm.D65

INPUTS = {"R": (1.0, 0.0, 0.0), "G": (0.0, 1.0, 0.0),
          "B": (0.0, 0.0, 1.0), "W": (1.0, 1.0, 1.0),
          # The secondaries are where a green-column boost leaks, and they are the whole
          # reason this is scored rather than reasoned about. Cyan and yellow both hold
          # green at full, so both take the boost in full — but neither was MEASURED, and
          # the dim channel in each sits beside a different pair of bright ones. They are
          # rendered here WITHOUT a crosstalk term, which is the optimistic case: if the
          # panel eats some of the boost there too, the real answer is between the two
          # columns printed.
          "C": (0.0, 1.0, 1.0), "M": (1.0, 0.0, 1.0), "Y": (1.0, 1.0, 0.0)}

# sRGB secondaries, from the spec primaries.
SRGB_SECOND = {"C": (0.2247, 0.3288), "M": (0.3209, 0.1542), "Y": (0.4193, 0.5052)}


def ratios_from(path, codes):
    """(R, B) emitted fraction beside full green, at the codes the run was driven at."""
    raw = {}
    for line in Path(path).read_text().splitlines():
        p = line.split("\t")
        if len(p) >= 4 and p[0].strip().isdigit():
            raw[int(p[0])] = [float(v) for v in p[1:4]]
    order = _analyze.crosstalk_patches(codes)
    xt_r, xt_b = codes

    def at(rgb):
        for i, (r, g, b, _n) in enumerate(order, start=1):
            if (r, g, b) == rgb:
                return raw[i]
        sys.exit(f"{path}: no {rgb} patch")

    def sub(a, b):
        return [a[i] - b[i] for i in range(3)]

    k, green = at((0, 0, 0)), at((0, 255, 0))
    return (sub(at((xt_r, 255, 0)), green)[1] / sub(at((xt_r, 0, 0)), k)[1],
            sub(at((0, 255, xt_b)), green)[1] / sub(at((0, 0, xt_b)), k)[1])


def render(M, P, name, ratios):
    """Where a primary lands, with crosstalk applied where the panel applies it.

    Only the green input gets the crosstalk term. Red, blue and white all run their
    dominant channel at full drive, where the panel measured additive.
    """
    d = mulv(M, INPUTS[name])
    if name == "G":
        d = [d[0] * ratios[0], d[1], d[2] * ratios[1]]
    X = [sum(P[i][j] * d[j] for j in range(3)) for i in range(3)]
    return xy(X)


def dxy(a, b):
    return ((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2) ** 0.5


def scored(M, P, ratios, label):
    tgt = dict(SRGB_PRIM)
    tgt["W"] = D65
    tgt.update(SRGB_SECOND)
    out = {n: render(M, P, n, ratios) for n in INPUTS}
    errs = {n: dxy(out[n], tgt[n]) for n in INPUTS}
    print(f"\n  {label}")
    for n in "RGBWCMY":
        note = "  (unmeasured crosstalk)" if n in "CY" else ""
        print(f"    {n}  {out[n][0]:.4f},{out[n][1]:.4f}   d_xy {errs[n]:.4f}{note}")
    prim = sum(errs[n] for n in "RGBW") / 4
    sec = sum(errs[n] for n in "CMY") / 3
    print(f"    mean R,G,B,W {prim:.4f}   mean C,M,Y {sec:.4f}   "
          f"all seven {sum(errs.values())/7:.4f}")
    return errs


def refold(M, P):
    """Row scales (sR, 1, sB) putting the PANEL-RENDERED white back on D65.

    derive-matrix's solve_scales is not reusable here. It solves in the CTM's own output
    space, which is exact for a base matrix built the way it builds one, and silently
    wrong for a matrix whose green column has been moved underneath it — it put white
    0.0203 off before this was solved against the panel instead.

    Here white drive is the row sums, the panel renders P·drive, and the two chromaticity
    equations x(X+Y+Z) = X and y(X+Y+Z) = Y are linear in (sR, sB) with sG pinned at 1.
    """
    w = [sum(row) for row in M]
    # Each channel's contribution to the rendered white, before scaling.
    c = [[P[i][j] * w[j] for j in range(3)] for i in range(3)]
    tx, ty = D65
    rows, rhs = [], []
    for t, i in ((tx, 0), (ty, 1)):
        sr = t * sum(c[r][0] for r in range(3)) - c[i][0]
        sb = t * sum(c[r][2] for r in range(3)) - c[i][2]
        rows.append((sr, sb))
        rhs.append(c[i][1] - t * sum(c[r][1] for r in range(3)))
    det = rows[0][0] * rows[1][1] - rows[0][1] * rows[1][0]
    s_r = (rhs[0] * rows[1][1] - rhs[1] * rows[0][1]) / det
    s_b = (rows[0][0] * rhs[1] - rows[1][0] * rhs[0]) / det
    s = (s_r, 1.0, s_b)
    return [[M[i][j] * s[i] for j in range(3)] for i in range(3)]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("crosstalk")
    ap.add_argument("panel", help="clamp-off 43-patch, for the panel's own primaries")
    ap.add_argument("--codes", default=None, help="R,B codes the crosstalk run used")
    ap.add_argument("--rust", action="store_true",
                    help="emit the corrected GAMUT constants for the patch")
    args = ap.parse_args()

    codes = ([int(v) for v in args.codes.split(",")] if args.codes
             else list(_analyze.crosstalk_codes()))
    ratios = ratios_from(args.crosstalk, codes)
    P = panel_matrix(load(args.panel))

    print(f"\n  crosstalk at codes {codes[0]},{codes[1]}: "
          f"R x{ratios[0]:.4f}, B x{ratios[1]:.4f}")
    print(f"  panel from {Path(args.panel).name}")

    M = [row[:] for row in MATRIX]
    base = scored(M, P, ratios, "leave — what is live now")

    # The green column, asked for enough that what ARRIVES is what the matrix intended.
    want = [M[0][1] / ratios[0], M[1][1], M[2][1] / ratios[1]]
    print(f"\n  green column {M[0][1]:.6f} / {M[1][1]:.6f} / {M[2][1]:.6f}"
          f"  ->  {want[0]:.6f} / {want[1]:.6f} / {want[2]:.6f}")

    boosted = [row[:] for row in M]
    for i in range(3):
        boosted[i][1] = want[i]

    a = scored(refold(boosted, P), P, ratios,
               "refold — boost, then re-solve the white fold")

    diag = [row[:] for row in M]
    for i in range(3):
        delta = want[i] - M[i][1]
        diag[i][1] = want[i]
        diag[i][i] -= delta          # hold the row sum, so white cannot move
    b = scored(diag, P, ratios, "diagonal — boost, hold every row sum")

    print("\n  row sums")
    for label, X in (("leave", M), ("refold", refold(boosted, P)), ("diagonal", diag)):
        print(f"    {label:9} {sum(X[0]):.6f} / {sum(X[1]):.6f} / {sum(X[2]):.6f}")

    print()
    best = min((sum(v.values()), n) for n, v in
               (("leave", base), ("refold", a), ("diagonal", b)))
    print(f"  lowest total error: {best[1]}")
    if best[1] == "leave":
        print("  -> no 3x3 rearrangement pays for itself here. The correction has to be "
              "level-dependent,\n     which means the LUTs or nothing.")

    if args.rust:
        emit_rust(diag)


def signed(w):
    return -(w & ~(1 << 63)) if w >> 63 else w


def to_s31_32(v):
    mag = round(abs(v) * 2**32)
    return mag | (1 << 63) if v < 0 else mag


def emit_rust(M):
    """The corrected GAMUT, with every row's INTEGER sum held at the shipped value.

    The shipped rows already sum to exactly round(scale_i * 2^32). This correction moves
    light between a row's diagonal and its green entry and must not move the row's total
    by even one LSB, because that total is what makes grays pass through bit-exact and
    what pins white. Forcing the integers is therefore not tidiness here — it is the
    entire argument that white cannot move, and it is checked below rather than assumed.
    """
    from clamp_constants import GAMUT as SHIPPED
    want = [sum(signed(SHIPPED[3 * i + j]) for j in range(3)) for i in range(3)]

    words = [[to_s31_32(M[i][j]) for j in range(3)] for i in range(3)]
    for i in range(3):
        drift = want[i] - sum(signed(w) for w in words[i])
        if drift:
            # The largest element, where one LSB is the smallest relative change.
            j = max(range(3), key=lambda c: abs(M[i][c]))
            words[i][j] += drift
            print(f"  row {i}: nudged [{i}][{j}] by {drift:+d} LSB "
                  f"({drift * 2**-32:+.3e}) to hold the shipped row sum")

    print("\n    const GAMUT: [u64; 9] = [")
    for i in range(3):
        print("        " + " ".join(f"0x{words[i][j]:x}," for j in range(3)))
    print("    ];")

    print("\n  row sums as integers, against the SHIPPED ones:")
    ok = True
    for i in range(3):
        got = sum(signed(w) for w in words[i])
        good = got == want[i]
        ok = ok and good
        print(f"    row {i}: {got} vs {want[i]}   {'OK' if good else 'CHANGED'}")
    print(f"\n  white and grays are {'untouched' if ok else 'NOT SAFE'} by construction.")
    changed = [(i, j) for i in range(3) for j in range(3)
               if words[i][j] != SHIPPED[3 * i + j]]
    print(f"  elements changed vs shipped: "
          f"{', '.join(f'[{i}][{j}]' for i, j in changed)}")


if __name__ == "__main__":
    main()
