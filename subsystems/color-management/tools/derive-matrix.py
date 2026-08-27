#!/usr/bin/env python3
"""Re-derive the sRGB->panel matrix and its white fold from a clamp-off session.

    derive-matrix.py <clamp-off 43-patch run> [--rust]

The shipped matrix was built from primaries measured 2026-08-16, before a spectral
correction existed, and against a panel that has since been put into a different picture
mode. Both of those are inputs, not conclusions, so when either moves the matrix has to
be rebuilt. This is that rebuild.

Construction, matching what shipped (results doc §16.4):

    M_panel = panel primaries, scaled so R+G+B lands on the panel's MEASURED white
    M_sRGB  = sRGB primaries, scaled so R+G+B lands on that SAME measured white
    base    = M_panel⁻¹ · M_sRGB
    final   = row i of base × scale_i    the white fold: sRGB white -> panel
                                         (sR, 1, sB), which emits the target white

Normalising both to the panel's own white rather than D65 is what makes the row sums come
out at exactly 1.0 and the matrix a pure chromaticity correction; white is then moved
separately by the fold, so the two cannot fight.

One detail the doc did not record, recovered by reproducing the shipped constants: they
were derived from primaries that were NOT black-subtracted. This script black-subtracts,
because the leak is an additive offset no linear matrix can undo and the drives only
control the signal above it — §19.6's lesson. That is a deliberate difference of about
0.004 per element, and it is why the self-check below reproduces the shipped matrix with
raw primaries while the derivation uses subtracted ones.

The scales are solved rather than chosen: with green pinned at 1.0, there is exactly one
(sR, sB) that lands the emitted white on the target chromaticity. Green is pinned because
it carries most of the luminance and the drives cannot exceed 1.0, so scaling the other
two down is the only direction available.

**This script validates itself before it derives anything.** It rebuilds the shipped
matrix from the 2026-08-16 primaries and diffs against the constants actually in the
patch. If that does not reproduce, the construction here is not the construction that
shipped and nothing below can be trusted — results doc §16.4's discipline, which caught a
transposed byte pair once already.
"""

import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
MEAS = HERE.parent / "measurements"

M_SRGB = [[0.4124564, 0.3575761, 0.1804375],
          [0.2126729, 0.7151522, 0.0721750],
          [0.0193339, 0.1191920, 0.9503041]]
D65 = (0.3127, 0.3290)

# The unscaled §16.4 matrix and the §17.8 white fold, as they sit in the patch today.
M_16_4 = [[0.968115, 0.029046, 0.002839],
          [-0.006819, 1.005887, 0.000931],
          [0.011806, 0.043628, 0.944565]]
# What the patch actually carries, so the "(shipped: ...)" line beside a freshly solved
# fold compares against the live clamp rather than a frozen copy of the 17.8 values.
# It printed 0.930843/1.0/0.788525 through two matrix re-derivations that had moved it.
from clamp_constants import WHITE_SCALES as SHIPPED_SCALES  # noqa: E402
IDX = {"W": 1, "R": 2, "G": 3, "B": 4, "K": 8}


def mul(A, B):
    return [[sum(A[i][k] * B[k][j] for k in range(3)) for j in range(3)]
            for i in range(3)]


def mulv(A, v):
    return [sum(A[i][k] * v[k] for k in range(3)) for i in range(3)]


def inv(A):
    d = (A[0][0] * (A[1][1] * A[2][2] - A[1][2] * A[2][1])
         - A[0][1] * (A[1][0] * A[2][2] - A[1][2] * A[2][0])
         + A[0][2] * (A[1][0] * A[2][1] - A[1][1] * A[2][0]))
    return [[(A[(j + 1) % 3][(i + 1) % 3] * A[(j + 2) % 3][(i + 2) % 3]
              - A[(j + 1) % 3][(i + 2) % 3] * A[(j + 2) % 3][(i + 1) % 3]) / d
             for j in range(3)] for i in range(3)]


def xy(v):
    s = sum(v)
    return (v[0] / s, v[1] / s) if s else (0.0, 0.0)


def load_raw(path):
    """Readings without the black subtraction — only for reproducing what shipped."""
    raw = {}
    for line in Path(path).read_text().splitlines():
        p = line.split("\t")
        if len(p) >= 4 and p[0].strip().isdigit():
            raw[int(p[0])] = [float(x) for x in p[1:4]]
    return {n: raw[i] for n, i in IDX.items()}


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


def panel_matrix(sess):
    """Columns are the channels' own XYZ at full drive: exactly M_panel."""
    return [[sess["R"][i], sess["G"][i], sess["B"][i]] for i in range(3)]


SRGB_PRIM = {"R": (0.6400, 0.3300), "G": (0.3000, 0.6000), "B": (0.1500, 0.0600)}


def rgb_to_xyz(prim, white):
    """Primaries + a white -> the RGB->XYZ matrix that maps (1,1,1) onto that white."""
    cols = [[prim[k][0] / prim[k][1], 1.0,
             (1 - prim[k][0] - prim[k][1]) / prim[k][1]] for k in "RGB"]
    A = [[cols[j][i] for j in range(3)] for i in range(3)]
    S = mulv(inv(A), white)
    return [[A[i][j] * S[j] for j in range(3)] for i in range(3)]


def base_matrix(prim, white):
    """Both sides normalised to the same white, so the row sums land on exactly 1.0."""
    return mul(inv(rgb_to_xyz(prim, white)), rgb_to_xyz(SRGB_PRIM, white))


def solve_scales(M, target=D65):
    """(sR, 1, sB) landing M·(sR,1,sB) on the target chromaticity.

    Two linear equations once the target is written as x(X+Y+Z) = X and the same for y,
    with sG pinned at 1. Solved directly rather than searched, so there is no tolerance
    to argue about."""
    tx, ty = target
    rows = []
    rhs = []
    for t, i in ((tx, 0), (ty, 1)):
        # t·(sR·ΣR + ΣG + sB·ΣB) = sR·M[i]R + M[i]G + sB·M[i]B
        sr = t * sum(M[r][0] for r in range(3)) - M[i][0]
        sb = t * sum(M[r][2] for r in range(3)) - M[i][2]
        rows.append((sr, sb))
        rhs.append(M[i][1] - t * sum(M[r][1] for r in range(3)))
    det = rows[0][0] * rows[1][1] - rows[0][1] * rows[1][0]
    s_r = (rhs[0] * rows[1][1] - rhs[1] * rows[0][1]) / det
    s_b = (rows[0][0] * rhs[1] - rows[1][0] * rhs[0]) / det
    return (s_r, 1.0, s_b)


def to_s31_32(v):
    """S31.32 sign-magnitude, the DRM CTM format, row-major."""
    mag = round(abs(v) * 2**32)
    return mag | (1 << 63) if v < 0 else mag


def emit(M, scales, label):
    final = [[M[i][j] * scales[i] for j in range(3)] for i in range(3)]
    print(f"\n  === {label} ===")
    for i in range(3):
        print("   " + "  ".join(f"{final[i][j]:+.6f}" for j in range(3))
              + f"     sum {sum(final[i]):.6f}")
    over = [i for i in range(3) if max(final[i]) > 1.0]
    print(f"  rows that clip at full drive: {over if over else 'none'}")
    return final


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("-")]

    # --- self-check: rebuild what shipped, from the inputs it was built from ---
    raw = load_raw(MEAS / "2026-08-16/lg-dp3/00-srgb-patches.txt")
    rebuilt = base_matrix({k: xy(raw[k]) for k in "RGB"}, raw["W"])
    worst = max(abs(rebuilt[i][j] - M_16_4[i][j])
                for i in range(3) for j in range(3))
    print("  === self-check: rebuild the shipped matrix from its own inputs ===")
    for i in range(3):
        print("   " + "  ".join(f"{rebuilt[i][j]:+.6f}" for j in range(3))
              + "   vs shipped   "
              + "  ".join(f"{M_16_4[i][j]:+.6f}" for j in range(3)))
    print(f"  worst element difference {worst:.6f}")
    if worst > 5e-5:
        sys.exit("\n  STOP: this construction does not reproduce the shipped matrix, so "
                 "it is not the construction that shipped. Fix that before deriving.\n")
    print("  reproduces — the construction below is the one that shipped.")

    if not args:
        print("\n  (no session given; self-check only)")
        return

    sess = load(args[0])
    M = panel_matrix(sess)
    prim = {k: xy(sess[k]) for k in "RGB"}
    print(f"\n  === panel measured in {Path(args[0]).name} ===")
    for k in "RGB":
        c = xy(sess[k])
        print(f"  {k}  {c[0]:.4f}, {c[1]:.4f}")
    w = xy(sess["W"])
    print(f"  white  {w[0]:.4f}, {w[1]:.4f}   ({sess['W'][1]:.2f} cd/m2)")

    # A clamp-ON session would hand us primaries that are already corrected, and the
    # derivation would happily fold the correction in a second time. Nothing in the file
    # says which it is, so judge it by the primaries: the native panel sits well outside
    # sRGB, a clamped one sits almost on it.
    spread = sum(((prim[k][0] - SRGB_PRIM[k][0]) ** 2
                  + (prim[k][1] - SRGB_PRIM[k][1]) ** 2) ** 0.5 for k in "RGB") / 3
    # Measured 2026-08-23 on this panel: native 0.0173, the same panel with the clamp on
    # 0.0069. The threshold splits those with room on both sides. It is a heuristic, so it
    # can be overridden — but not silently.
    if spread < 0.012 and "--allow-clamped" not in sys.argv:
        sys.exit(f"\n  STOP: these primaries average {spread:.4f} from the sRGB spec, "
                 f"which is where a CLAMPED panel sits (0.0069 measured) rather than a "
                 f"native one (0.0173). Deriving from a clamped session folds the "
                 f"correction in twice. Use a clamp-off run, or --allow-clamped if you "
                 f"are certain.\n")
    print(f"  primaries sit {spread:.4f} from sRGB on average — consistent with a native,"
          f" unclamped panel")

    scales = solve_scales(M)
    print(f"\n  white-fold scales solved for D65: "
          f"R {scales[0]:.6f} / G {scales[1]:.6f} / B {scales[2]:.6f}")
    print(f"  (shipped: R {SHIPPED_SCALES[0]:.6f} / G {SHIPPED_SCALES[1]:.6f} / "
          f"B {SHIPPED_SCALES[2]:.6f})")
    check = xy(mulv(M, scales))
    print(f"  lands white at {check[0]:.4f}, {check[1]:.4f}  (D65 {D65[0]}, {D65[1]})")
    if max(scales) > 1.0:
        sys.exit("  STOP: a scale exceeds full drive; the target is out of reach.")

    base = base_matrix(prim, sess["W"])
    print("  base row sums: " + "  ".join(f"{sum(base[i]):.9f}" for i in range(3)))
    final = emit(base, scales, "new matrix, ready for the patch")

    # Force the integer row sums, rather than hoping rounding lands there. A row summing
    # to 0.999999 tints and darkens every gray by a hair; forcing the integers keeps grays
    # bit-exact and stops the clamp fighting the white fold (results doc §16.4).
    words = [[to_s31_32(final[i][j]) for j in range(3)] for i in range(3)]
    for i in range(3):
        want = round(scales[i] * 2**32)
        signed = lambda w: -(w & ~(1 << 63)) if w >> 63 else w  # noqa: E731
        drift = want - sum(signed(w) for w in words[i])
        if drift:
            # Put the correction on the largest element, where one LSB is the smallest
            # relative change: 2^-32 against ~1.0 rather than against ~0.003.
            j = max(range(3), key=lambda c: abs(final[i][c]))
            words[i][j] += drift
            print(f"  row {i}: nudged element [{i}][{j}] by {drift:+d} LSB "
                  f"({drift * 2**-32:+.3e}) to force the row sum")

    if "--rust" in sys.argv:
        print("\n        const GAMUT: [u64; 9] = [")
        for i in range(3):
            for j in range(3):
                print(f"            0x{words[i][j]:x},")
        print("        ];")
        print("\n  Row sums as integers (each must equal round(scale_i * 2^32)):")
        for i in range(3):
            signed = lambda w: -(w & ~(1 << 63)) if w >> 63 else w  # noqa: E731
            got = sum(signed(w) for w in words[i])
            want = round(scales[i] * 2**32)
            print(f"    row {i}: {got} vs {want}   {'OK' if got == want else 'STILL OFF'}")


if __name__ == "__main__":
    main()
