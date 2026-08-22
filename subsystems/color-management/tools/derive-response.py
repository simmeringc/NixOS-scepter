#!/usr/bin/env python3
"""Derive the panel's tone response, and the LUT constants the niri patch needs.

The sRGB clamp runs DEGAMMA -> CTM -> GAMMA_LUT. Both 1-D stages currently carry the
sRGB piecewise curve, but the panel decodes with its own response, so the CTM's small
off-diagonal contributions arrive starved (results doc section 17.5). The fix is to build
both stages from the panel's own measured response P: DEGAMMA = P, GAMMA = P inverse.
Grays still pass through bit-exact (the two stages stay exact inverses of each other) and
the CTM finally operates on the light the panel actually emits.

The CTM is untouched: section 16.4 derived it in linear light from the measured primaries,
which is independent of whatever transfer curve carries values into and out of it.

Inputs are the 43-patch files under ../measurements. Readings 9..19 are the gray ramp at
code values [0, 26, 51, 77, 102, 128, 153, 179, 204, 230, 255]; reading 1 is white and
2..4 the primaries (page order lives in patch-display.html).

Usage:
    derive-response.py            # derivation, model comparison, prediction
    derive-response.py --rust     # emit the Rust constants for the patch
"""

import math
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
MEAS = HERE.parent / "measurements"

GRAY_CODES = [0, 26, 51, 77, 102, 128, 153, 179, 204, 230, 255]
GRAY_FIRST_READING = 9  # 1-based index of "gray 0%" in the sRGB page order
WHITE, RED, GREEN, BLUE, BLACK = 1, 2, 3, 4, 8

# Grays pass through the clamp bit-exact by construction (the CTM's integer row sums are
# forced), so a clamp-on ramp measures the same P as a clamp-off one. Fitting all three
# tests that claim as much as it tests the fit.
#
# Only the first two are averaged into the shipped curve. The 08-18 session's gray-100%
# reading is byte-identical to its white reading across 18 patches — in the spotread log
# too — which is not physically possible at six significant figures with a 0.08%
# repeatability. One of the two is a stale readback, so that session has no independent
# white anchor and its NOTES' "repeatability 0.00 %" is an artifact, not a result. It
# still agrees with the others, so it stays as corroboration.
SESSIONS = [
    ("2026-08-16 clamp off", "2026-08-16/lg-dp3/00-srgb-patches.txt", True),
    ("2026-08-20 clamp+fold, corrected", "2026-08-20/lg-dp3/00-srgb-patches.txt", True),
    ("2026-08-18 clamp on", "2026-08-18/lg-dp3/00-srgb-patches.txt", False),
]

# Section 17.8's shipped CTM, decoded back to floats: diag(white scales) . M_16.4.
WHITE_SCALES = (0.930843, 1.0, 0.788525)
M_16_4 = (
    (0.968115, 0.029046, 0.002839),
    (-0.006819, 1.005887, 0.000931),
    (0.011806, 0.043628, 0.944565),
)
CTM = tuple(
    tuple(WHITE_SCALES[i] * v for v in row) for i, row in enumerate(M_16_4)
)

SRGB_SPEC = {"red": (0.640, 0.330), "green": (0.300, 0.600), "blue": (0.150, 0.060)}


# --------------------------------------------------------------------------- reading


def read_session(path):
    """{reading_number: (X, Y, Z)} from a spotread session file."""
    out = {}
    for line in Path(path).read_text().splitlines():
        parts = line.split("\t")
        if len(parts) < 4 or not parts[0].strip().isdigit():
            continue
        out[int(parts[0])] = tuple(float(p) for p in parts[1:4])
    return out


def ramp(readings):
    """[(s, L)] — code/255 against black-subtracted, white-normalized Y."""
    ys = [readings[GRAY_FIRST_READING + i][1] for i in range(len(GRAY_CODES))]
    black, span = ys[0], ys[-1] - ys[0]
    return [(c / 255.0, (y - black) / span) for c, y in zip(GRAY_CODES, ys)]


# ---------------------------------------------------------------------------- models


def srgb_decode(s):
    return s / 12.92 if s <= 0.040449936 else ((s + 0.055) / 1.055) ** 2.4


def srgb_encode(l):
    return 12.92 * l if l <= 0.0031308 else 1.055 * l ** (1 / 2.4) - 0.055


def fit_power(points):
    """Single exponent, least squares in log-log, endpoints excluded."""
    pts = [(math.log(s), math.log(l)) for s, l in points if 0.0 < s < 1.0 and l > 0.0]
    n = len(pts)
    sx, sy = sum(a for a, _ in pts), sum(b for _, b in pts)
    sxx, sxy = sum(a * a for a, _ in pts), sum(a * b for a, b in pts)
    slope = (n * sxy - sx * sy) / (n * sxx - sx * sx)
    return slope


def fit_gog(points):
    """Gain-offset-gamma: L = ((s + b) / (1 + b))^g, clamped at zero.

    b < 0 models an LCD that stays dark until some threshold code, which is the shape
    the measured low end has. Two parameters, fitted by nested golden-section search on
    the relative-error RMS (relative, so the low end is not drowned out by the top).
    """

    def rms(b, g):
        err = 0.0
        n = 0
        for s, l in points:
            if not 0.0 < s < 1.0 or l <= 0.0:
                continue
            pred = max(0.0, (s + b) / (1 + b)) ** g
            err += ((pred - l) / l) ** 2
            n += 1
        return math.sqrt(err / n)

    def ternary(f, lo, hi, iters=120):
        for _ in range(iters):
            c, d = lo + (hi - lo) / 3, hi - (hi - lo) / 3
            if f(c) < f(d):
                hi = d
            else:
                lo = c
        return (lo + hi) / 2

    best_g = lambda b_: ternary(lambda g_: rms(b_, g_), 1.5, 3.0)  # noqa: E731
    b = ternary(lambda b_: rms(b_, best_g(b_)), -0.05, 0.05)
    return b, best_g(b)


def pchip_slopes(xs, ys):
    """Fritsch-Carlson monotone slopes: C1, no overshoot, no invented extrema."""
    n = len(xs)
    h = [xs[i + 1] - xs[i] for i in range(n - 1)]
    delta = [(ys[i + 1] - ys[i]) / h[i] for i in range(n - 1)]
    m = [0.0] * n
    m[0], m[-1] = delta[0], delta[-1]
    for i in range(1, n - 1):
        if delta[i - 1] * delta[i] <= 0:
            m[i] = 0.0
        else:
            w1, w2 = 2 * h[i] + h[i - 1], h[i] + 2 * h[i - 1]
            m[i] = (w1 + w2) / (w1 / delta[i - 1] + w2 / delta[i])
    return m


class Pchip:
    """Monotone cubic through (xs, ys)."""

    def __init__(self, xs, ys):
        self.xs, self.ys, self.m = xs, ys, pchip_slopes(xs, ys)

    def __call__(self, x):
        xs, ys, m = self.xs, self.ys, self.m
        if x <= xs[0]:
            return ys[0] + m[0] * (x - xs[0])
        if x >= xs[-1]:
            return ys[-1] + m[-1] * (x - xs[-1])
        lo, hi = 0, len(xs) - 1
        while hi - lo > 1:
            mid = (lo + hi) // 2
            if xs[mid] <= x:
                lo = mid
            else:
                hi = mid
        h = xs[hi] - xs[lo]
        t = (x - xs[lo]) / h
        t2, t3 = t * t, t * t * t
        return (
            (2 * t3 - 3 * t2 + 1) * ys[lo]
            + (t3 - 2 * t2 + t) * h * m[lo]
            + (-2 * t3 + 3 * t2) * ys[hi]
            + (t3 - t2) * h * m[hi]
        )


def make_knot_response(points):
    """P from the measured knots: monotone cubic in log-log.

    Log-log is the domain a power law is straight in, so interpolation between knots and
    the run down to black both behave like the power law the panel physically is, instead
    of like a chord across a curve. Endpoints are exact: P(0) = 0, P(1) = 1.
    """
    interior = [(s, l) for s, l in points if 0.0 < s < 1.0 and l > 0.0]
    xs = [math.log(s) for s, _ in interior] + [0.0]
    ys = [math.log(l) for _, l in interior] + [0.0]
    curve = Pchip(xs, ys)

    def decode(s):
        if s <= 0.0:
            return 0.0
        if s >= 1.0:
            return 1.0
        return math.exp(curve(math.log(s)))

    return decode


def invert(f, lo=0.0, hi=1.0, iters=60):
    """Numeric inverse by bisection — the encode LUT must invert the exact decode LUT,
    not some other model of it, or grays stop passing through."""

    def g(y):
        if y <= f(lo):
            return lo
        if y >= f(hi):
            return hi
        a, b = lo, hi
        for _ in range(iters):
            mid = (a + b) / 2
            if f(mid) < y:
                a = mid
            else:
                b = mid
        return (a + b) / 2

    return g


# ------------------------------------------------------------------------ prediction


def xy(v):
    total = sum(v)
    return (v[0] / total, v[1] / total) if total else (0.0, 0.0)


def simulate(codes, lut_decode, lut_encode, panel, prim, black):
    """Emitted XYZ for one sRGB code triple, through DEGAMMA -> CTM -> GAMMA -> panel."""
    lin = [lut_decode(c / 255.0) for c in codes]
    mixed = [
        max(0.0, min(1.0, sum(CTM[i][j] * lin[j] for j in range(3)))) for i in range(3)
    ]
    emitted = [panel(lut_encode(v)) for v in mixed]
    return [
        sum(prim[ch][k] * emitted[ch] for ch in range(3)) + black[k] for k in range(3)
    ]


def colorchecker_de00(lut_decode, lut_encode, panel, prim, black):
    """Mean/max media-relative dE00 over the 24 ColorChecker patches.

    Scored exactly as analyze.py does — measured Lab against the simulated white, sRGB
    reference Lab against its own — so the numbers are comparable to the ones in the
    results doc rather than merely internally consistent.
    """
    an = _analyze()
    white = simulate((255, 255, 255), lut_decode, lut_encode, panel, prim, black)
    ref_white = an.srgb_to_xyz((255, 255, 255))
    des = []
    for r, g, b, name in an.COLORCHECKER:
        got = simulate((r, g, b), lut_decode, lut_encode, panel, prim, black)
        d = an.de00(
            an.xyz_to_lab(an.srgb_to_xyz((r, g, b)), ref_white),
            an.xyz_to_lab(got, white),
        )
        des.append((d, name))
    vals = [d for d, _ in des]
    return sum(vals) / len(vals), max(des), sum(1 for v in vals if v > 2.0)


def _analyze():
    """analyze.py holds the patch list and the dE00 implementation; reuse rather than
    restate them, so a fix to either lands in one place."""
    import importlib.util

    spec = importlib.util.spec_from_file_location("analyze", HERE / "analyze.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def predict_primary(lut_decode, lut_encode, panel, prim, black, index):
    """Push an sRGB primary through DEGAMMA -> CTM -> GAMMA -> panel and report xy.

    `lut_decode`/`lut_encode` are what the two 1-D stages carry and are what this change
    swaps. `panel` is the glass's own response and is fixed: it is the thing being
    corrected for, not a choice. The whole bug in section 17.5 is that the LUT encode and
    `panel` are different functions, so what the CTM asked for is not what gets emitted.
    """
    src = [0.0, 0.0, 0.0]
    src[index] = 1.0
    lin = [lut_decode(v) for v in src]
    mixed = [
        max(0.0, min(1.0, sum(CTM[i][j] * lin[j] for j in range(3)))) for i in range(3)
    ]
    emitted = [panel(lut_encode(v)) for v in mixed]
    out = [
        sum(prim[ch][k] * emitted[ch] for ch in range(3)) + black[k] for k in range(3)
    ]
    return xy(out), mixed, emitted


def dxy(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


# ------------------------------------------------------------------------------ main


def main():
    loaded = []
    for label, rel, shipped in SESSIONS:
        path = MEAS / rel
        if not path.exists():
            print(f"missing: {path}", file=sys.stderr)
            continue
        readings = read_session(path)
        loaded.append((label, shipped, ramp(readings), readings))

    print("=== per-session ramps ===")
    for label, shipped, pts, _ in loaded:
        g = fit_power(pts)
        mark = "shipped" if shipped else "corroboration"
        print(f"  {label:38s} power fit {g:.4f}   ({mark})")

    print("\n=== cross-session agreement (max |dL|) ===")
    for i in range(len(loaded)):
        for j in range(i + 1, len(loaded)):
            worst = max(abs(a[1] - b[1]) for a, b in zip(loaded[i][2], loaded[j][2]))
            print(f"  {loaded[i][0][:24]:26s} vs {loaded[j][0][:24]:26s} {worst:.5f}")

    # The shipped curve: the mean of the sessions whose white anchor is independent.
    used = [pts for _, shipped, pts, _ in loaded if shipped]
    mean = [
        (s, sum(p[i][1] for p in used) / len(used))
        for i, (s, _) in enumerate(used[0])
    ]
    spread = [max(p[i][1] for p in used) - min(p[i][1] for p in used) for i in range(11)]

    print(f"\n=== averaged ramp ({len(used)} sessions) ===")
    print("  code      s          L      spread   sRGB EOTF    ratio")
    for (s, l), sp in zip(mean, spread):
        r = f"{l / srgb_decode(s):.4f}" if s > 0 else "  --  "
        print(f"  {round(s * 255):4d}  {s:.4f}  {l:.6f}  {sp:.5f}  {srgb_decode(s):.6f}   {r}")

    # Which model to carry into the patch.
    print("\n=== model comparison (RMS relative error vs the averaged ramp) ===")
    interior = [(s, l) for s, l in mean if 0.0 < s < 1.0 and l > 0.0]

    def rms_rel(f):
        return math.sqrt(sum(((f(s) - l) / l) ** 2 for s, l in interior) / len(interior))

    def worst_rel(f):
        return max(abs((f(s) - l) / l) for s, l in interior)

    g_pow = fit_power(mean)
    b_gog, g_gog = fit_gog(mean)
    gog = lambda s: max(0.0, (s + b_gog) / (1 + b_gog)) ** g_gog  # noqa: E731
    knot = make_knot_response(mean)

    # The session spread expressed the same way, as the floor any model should hit.
    floor = math.sqrt(
        sum((sp / l) ** 2 for (s, l), sp in zip(mean, spread) if 0 < s < 1 and l > 0)
        / len(interior)
    )

    models = [
        ("sRGB piecewise (what ships today)", srgb_decode),
        (f"pure power s^{g_pow:.4f}", lambda s: s**g_pow),
        (f"GOG b={b_gog:+.5f} g={g_gog:.4f}", gog),
        ("measured knots, log-log monotone", knot),
    ]
    for name, f in models:
        print(f"  {name:36s} rms {rms_rel(f) * 100:6.2f}%   worst {worst_rel(f) * 100:6.2f}%")
    print(f"  {'(between-session spread, the floor)':36s} rms {floor * 100:6.2f}%")

    # Smoothness: interpolating measured points puts measurement noise into the transfer
    # curve, and a curve that wobbles bands a gradient. What matters is the local exponent
    # (the log-log slope), so sample it densely and look for reversals and jumps.
    print("\n=== knot curve smoothness (local exponent d log L / d log s) ===")
    step = 0.002
    prev_s, prev_g = None, None
    slopes = []
    s_val = 0.02
    while s_val < 1.0:
        lo_, hi_ = s_val * (1 - 1e-4), s_val * (1 + 1e-4)
        g_local = (math.log(knot(hi_)) - math.log(knot(lo_))) / (
            math.log(hi_) - math.log(lo_)
        )
        slopes.append((s_val, g_local))
        prev_s, prev_g = s_val, g_local
        s_val += step
    print(f"  exponent range {min(g for _, g in slopes):.3f} .. {max(g for _, g in slopes):.3f}")
    jumps = max(
        abs(slopes[i + 1][1] - slopes[i][1]) for i in range(len(slopes) - 1)
    )
    print(f"  max step-to-step change over {step} in s: {jumps:.4f}")
    print("  sampled:  " + "  ".join(
        f"{s:.2f}->{g:.3f}" for s, g in slopes if abs((s * 100) % 10) < 0.5
    ))
    mono = all(knot(i / 2048) < knot((i + 1) / 2048) for i in range(2048))
    print(f"  strictly increasing over 2048 steps: {mono}")

    # Round-trip: encode must invert decode, or grays move.
    enc = invert(knot)
    worst_rt = max(abs(enc(knot(i / 4096)) - i / 4096) for i in range(1, 4097))
    print(f"\n=== round trip: max |P^-1(P(s)) - s| over 4096 steps: {worst_rt:.2e} ===")

    # Prediction for the test run, using the clamp-off primaries section 16.4 derived from.
    native = dict(zip(("label", "shipped", "pts", "readings"), loaded[0]))
    r = native["readings"]
    black = r[BLACK]
    prim = [tuple(r[i][k] - black[k] for k in range(3)) for i in (RED, GREEN, BLUE)]

    print("\n=== predicted primaries: today's sRGB curves vs the measured curve ===")
    print("  (the panel's own decode is the measured curve in both rows — only the LUTs move)")
    print("  primary   LUT stages          x        y      d_xy vs spec")
    for name, idx in (("red", 0), ("green", 1), ("blue", 2)):
        spec = SRGB_SPEC[name]
        now, _, _ = predict_primary(srgb_decode, srgb_encode, knot, prim, black, idx)
        fix, _, _ = predict_primary(knot, enc, knot, prim, black, idx)
        print(f"  {name:8s}  sRGB curves      {now[0]:.4f}  {now[1]:.4f}    {dxy(now, spec):.4f}")
        print(f"  {'':8s}  measured curve   {fix[0]:.4f}  {fix[1]:.4f}    {dxy(fix, spec):.4f}")

    print("\n  measured on glass 2026-08-20 (clamp+fold, corrected meter):")
    for name, idx in (("red", RED), ("green", GREEN), ("blue", BLUE)):
        m20 = read_session(MEAS / SESSIONS[1][1])
        got = xy(m20[idx])
        print(f"    {name:8s} {got[0]:.4f}  {got[1]:.4f}    {dxy(got, SRGB_SPEC[name]):.4f}")

    # --- the prediction that matters, and the check that it can be believed -----------
    an = _analyze()

    print("\n=== forward model validated against a session it did not see ===")
    print("  Simulate the shipped pipeline (sRGB curves) and score it exactly as")
    print("  analyze.py scores the real 2026-08-18 run. Both use the same uncorrected")
    print("  meter and the same 08-16 primaries, so meter error cancels.")
    sim_mean, sim_worst, sim_over = colorchecker_de00(
        srgb_decode, srgb_encode, knot, prim, black
    )
    print(f"    simulated   mean dE00 {sim_mean:.2f}   max {sim_worst[0]:.2f} ({sim_worst[1]})   over 2.0: {sim_over}/24")
    real = read_session(MEAS / "2026-08-18/lg-dp3/00-srgb-patches.txt")
    rw = real[WHITE]
    des = []
    for i, (r_, g_, b_, nm) in enumerate(an.COLORCHECKER):
        mlab = an.xyz_to_lab(real[20 + i], rw)
        rlab = an.xyz_to_lab(an.srgb_to_xyz((r_, g_, b_)), an.srgb_to_xyz((255, 255, 255)))
        des.append((an.de00(rlab, mlab), nm))
    rv = [d for d, _ in des]
    print(f"    measured    mean dE00 {sum(rv) / len(rv):.2f}   max {max(des)[0]:.2f} ({max(des)[1]})   over 2.0: {sum(1 for v in rv if v > 2)}/24")

    print("\n=== predicted effect of the change (same primaries, same CTM) ===")
    fix_mean, fix_worst, fix_over = colorchecker_de00(knot, enc, knot, prim, black)
    print(f"  sRGB curves (today)   mean {sim_mean:.2f}   max {sim_worst[0]:.2f} ({sim_worst[1]})   over 2.0: {sim_over}/24")
    print(f"  measured curve (fix)  mean {fix_mean:.2f}   max {fix_worst[0]:.2f} ({fix_worst[1]})   over 2.0: {fix_over}/24")
    print(f"  delta                 mean {fix_mean - sim_mean:+.2f}")

    if "--rust" in sys.argv:
        print("\n=== Rust constants for niri-srgb-clamp.patch ===")
        print("const RESPONSE_KNOTS: [(f64, f64); %d] = [" % len(mean))
        for s, l in mean:
            print(f"    ({s:.9f}, {l:.9f}),")
        print("];")


if __name__ == "__main__":
    main()
