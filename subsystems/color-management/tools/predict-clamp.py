#!/usr/bin/env python3
"""What the shipped clamp should land on, computed before it is measured.

A verification session that only asks "is it better?" can be satisfied by almost
any result. This states, in advance, where each sRGB primary should land, so the
session that follows either confirms a number or refutes it.

Two predictions per primary, because the panel is not the linear device the
matrix assumes:

  ideal      P · (M · s) — the matrix's own design target, what would be measured
             if each channel emitted the same light regardless of its neighbours.
  crosstalk  the same with the dim channels scaled by the ratios measured on this
             panel. A 3x3 cannot express "a dim channel is worth less beside a
             bright one", so this is the error the matrix structurally cannot fix.

Green is the one with both, because the crosstalk set was driven at the codes the
clamp emits for green. Red, blue and white are quoted ideal-only: all three run
their dominant channel at full drive, where this panel measured additive to
d_xy 0.0009, so there is nothing for a crosstalk term to correct.

    ./predict-clamp.py <clamp-off 43-patch, same panel state> [--crosstalk <file>]
"""

import argparse
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

from clamp_constants import MATRIX, WHITE_SCALES  # noqa: E402
import analyze as _analyze  # noqa: E402  (the one patch-order source)
import importlib.util  # noqa: E402

# The linear drives the crosstalk set's codes stand for. They were chosen for the
# matrix that shipped BEFORE the re-derivation, so if the current green row asks
# for something far from these, the measured ratios are being read off-level.
XT_LINEAR = {"R": 0.0270, "B": 0.0344}
# ...which correspond to the frozen codes 47 and 53. A run taken at the DERIVED codes is
# on-level by construction and this warning will not fire for it.
LEGACY_LINEAR_CODES = (47, 53)

_spec = importlib.util.spec_from_file_location(
    "derive_matrix", HERE / "derive-matrix.py")
_dm = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_dm)

load, panel_matrix, mulv, xy = _dm.load, _dm.panel_matrix, _dm.mulv, _dm.xy
SRGB_PRIM, D65 = _dm.SRGB_PRIM, _dm.D65

# Linear sRGB inputs. The CTM sees linear light: the response LUTs decode before
# it and re-encode after, so the matrix's input for "full green" is exactly 1.0.
INPUTS = {"R": (1.0, 0.0, 0.0), "G": (0.0, 1.0, 0.0),
          "B": (0.0, 0.0, 1.0), "W": (1.0, 1.0, 1.0)}


def crosstalk_ratios(path, codes=None):
    """(R, B) contribution beside full green, as a fraction of the same drive alone.

    Patches are located by the RGB they were drawn with, not by position. Hardcoding
    positions here got the black patch one slot early and produced a NEGATIVE
    crosstalk ratio, which is not a value the quantity can take — so the arithmetic
    below now names what it wants and asks the one patch-order source for it.
    """
    raw = {}
    for line in Path(path).read_text().splitlines():
        p = line.split("\t")
        if len(p) >= 4 and p[0].strip().isdigit():
            raw[int(p[0])] = [float(v) for v in p[1:4]]

    order = _analyze.crosstalk_patches(codes)
    xt_r, xt_b = codes if codes else _analyze.crosstalk_codes()

    def at(rgb):
        # 1-based patch numbers in the file; first match wins, so the repeats at
        # the end of the set stay out of it.
        for i, (r, g, b, _label) in enumerate(order, start=1):
            if (r, g, b) == rgb:
                if i not in raw:
                    sys.exit(f"{path}: patch {i} {rgb} missing — short run?")
                return raw[i]
        sys.exit(f"{path}: no {rgb} patch — not a crosstalk run")

    def sub(a, b):
        return [a[i] - b[i] for i in range(3)]

    k = at((0, 0, 0))
    green = at((0, 255, 0))
    r_alone = sub(at((xt_r, 0, 0)), k)
    b_alone = sub(at((0, 0, xt_b)), k)
    r_beside = sub(at((xt_r, 255, 0)), green)
    b_beside = sub(at((0, 255, xt_b)), green)
    ratios = (r_beside[1] / r_alone[1], b_beside[1] / b_alone[1])
    if not all(0.0 < v <= 1.05 for v in ratios):
        sys.exit(f"{path}: crosstalk ratios {ratios} are not physical — a dim "
                 f"channel cannot emit negative light or gain from a neighbour")
    return ratios, (xt_r, xt_b)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("clamp_off", help="43-patch run, clamp OFF, panel as it is now")
    ap.add_argument("--crosstalk", help="crosstalk run from the same panel state")
    ap.add_argument("--crosstalk-codes", default=None,
                    help="the R,B codes that run was actually driven at. Defaults to "
                         "what the shipped matrix encodes to; pass 47,53 for anything "
                         "captured before 2026-08-25, whose codes were frozen.")
    args = ap.parse_args()

    sess = load(args.clamp_off)
    P = panel_matrix(sess)

    print(f"\n  panel from {Path(args.clamp_off).name}")
    for name in "RGB":
        print(f"    native {name}  {xy(sess[name])[0]:.4f},{xy(sess[name])[1]:.4f}")
    wx, wy = xy(sess["W"])
    print(f"    native W  {wx:.4f},{wy:.4f}   Y {sess['W'][1]:.2f} cd/m2")

    print(f"\n  clamp matrix row sums {WHITE_SCALES[0]:.6f} / "
          f"{WHITE_SCALES[1]:.6f} / {WHITE_SCALES[2]:.6f}")

    ratios = None
    if args.crosstalk:
        want = ([int(v) for v in args.crosstalk_codes.split(",")]
                if args.crosstalk_codes else None)
        ratios, codes = crosstalk_ratios(args.crosstalk, want)
        print(f"  crosstalk beside full green: R x{ratios[0]:.4f}, "
              f"B x{ratios[1]:.4f}  (codes {codes[0]}, {codes[1]})")
        drive_now = mulv(MATRIX, INPUTS["G"])
        for ch, i in (("R", 0), ("B", 2)):
            if tuple(codes) != LEGACY_LINEAR_CODES:
                continue          # derived codes are on-level by construction
            was, now = XT_LINEAR[ch], drive_now[i]
            if not 0.6 < now / was < 1.6:
                print(f"  !! the green row now asks {ch} for linear {now:.4f}, "
                      f"but the ratio was measured at {was:.4f} "
                      f"({now / was:.2f}x). Off-level: treat the crosstalk "
                      f"prediction as a bound, not a number.")

    targets = dict(SRGB_PRIM)
    targets["W"] = D65

    print(f"\n  {'':4} {'target':>15}  {'predicted':>15}  {'d_xy':>7}  model")
    rows = []
    for name, s in INPUTS.items():
        drive = mulv(MATRIX, s)
        tx, ty = targets[name]

        variants = [("ideal", drive)]
        if name == "G" and ratios:
            variants.append(("+crosstalk", [drive[0] * ratios[0], drive[1],
                                            drive[2] * ratios[1]]))
        for label, d in variants:
            if min(d) < -1e-9:
                print(f"  {name:4} drive has a negative channel {d} — clips")
            X = [sum(P[i][j] * d[j] for j in range(3)) for i in range(3)]
            px, py = xy(X)
            dxy = ((px - tx) ** 2 + (py - ty) ** 2) ** 0.5
            print(f"  {name:4} {tx:7.4f},{ty:6.4f}  {px:7.4f},{py:6.4f}  "
                  f"{dxy:7.4f}  {label}")
            rows.append((name, label, px, py, dxy))

        over = [c for c in "RGB" if drive["RGB".index(c)] > 1.0]
        if over:
            print(f"  {'':4} drive over full scale on {','.join(over)} — clips")

    print("\n  Refutable claims for the session about to run, clamp ON, "
          "black-subtracted:")
    g_ideal = next((r for r in rows if r[0] == "G" and r[1] == "ideal"), None)
    g_xt = next((r for r in rows if r[0] == "G" and r[1] == "+crosstalk"), None)
    for name in "RBW":
        r = next(x for x in rows if x[0] == name)
        print(f"    {name} lands within ~0.002 of {r[2]:.4f},{r[3]:.4f}")
    if g_ideal:
        print(f"    G lands near {g_ideal[2]:.4f},{g_ideal[3]:.4f} if the panel is "
              f"linear (d_xy {g_ideal[4]:.4f} from sRGB)")
    if g_xt:
        print(f"    G lands near {g_xt[2]:.4f},{g_xt[3]:.4f} if crosstalk still "
              f"rules (d_xy {g_xt[4]:.4f} from sRGB)")
        print("    Whichever it lands on names the next move: crosstalk means "
              "the drive levels\n    need the correction folded in, and no 3x3 "
              "will do it.")
    print()


if __name__ == "__main__":
    main()
