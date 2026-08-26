#!/usr/bin/env python3
"""Analyze a spotread log against the patch-display.html patch order.

Usage: analyze.py <spotread-log.txt>

The log must be a `spotread -e -x ...` run over tools/patch-display.html's sRGB
set, in page order, one reading per patch, 43 readings.

Everything here is media-relative: measured patches are converted to Lab against
the *measured* white, and sRGB references against D65. That deliberately factors
the display's white point out of the per-patch numbers, because a white point
error and a rendering error need different fixes, and because an uncorrected
colorimeter puts its own error mostly into white. The white point is reported
separately, on its own terms.
"""

import sys
import math

# Patch order — must match tools/patch-display.html srgbSet().
GRAY = [0, 26, 51, 77, 102, 128, 153, 179, 204, 230, 255]
# ... and shadowSet(). The fine ramp over the codes where the clamp's two 1-D stages
# disagree; bounded below at 8 because the panel's leak equals signal near code 11.
SHADOW = [8, 12, 16, 20, 24, 28, 32, 40, 48, 56, 64]
COLORCHECKER = [
    (115, 82, 68, "dark skin"), (194, 150, 130, "light skin"),
    (98, 122, 157, "blue sky"), (87, 108, 67, "foliage"),
    (133, 128, 177, "blue flower"), (103, 189, 170, "bluish green"),
    (214, 126, 44, "orange"), (80, 91, 166, "purplish blue"),
    (193, 90, 99, "moderate red"), (94, 60, 108, "purple"),
    (157, 188, 64, "yellow green"), (224, 163, 46, "orange yellow"),
    (56, 61, 150, "blue"), (70, 148, 73, "green"),
    (175, 54, 60, "red"), (231, 199, 31, "yellow"),
    (187, 86, 149, "magenta"), (8, 133, 161, "cyan"),
    (243, 243, 242, "white 9.5"), (200, 200, 200, "neutral 8"),
    (160, 160, 160, "neutral 6.5"), (122, 122, 121, "neutral 5"),
    (85, 85, 85, "neutral 3.5"), (52, 52, 52, "black 2"),
]

def patches():
    p = [(255, 255, 255, "white 100%"), (255, 0, 0, "primary red"),
         (0, 255, 0, "primary green"), (0, 0, 255, "primary blue"),
         (0, 255, 255, "secondary cyan"), (255, 0, 255, "secondary magenta"),
         (255, 255, 0, "secondary yellow"), (0, 0, 0, "black")]
    p += [(v, v, v, f"gray {i*10}%") for i, v in enumerate(GRAY)]
    p += [(r, g, b, f"CC{i+1:02d} {n}") for i, (r, g, b, n) in enumerate(COLORCHECKER)]
    return p


def crosstalk_codes():
    """The codes the clamp actually emits for R and B when handed full sRGB green.

    DEGAMMA(0,1,0) is (0,1,0) in linear light, the CTM turns that into the green row,
    and GAMMA = P inverse encodes it back to codes. So the drive levels follow from the
    shipped matrix and the shipped response curve, and both are read from the patch.

    They were frozen at 47 and 53 until 2026-08-25, which was right for the matrix of
    the day and wrong for the one that replaced it: the re-derived green row asks red for
    linear 0.0123 where the old one asked 0.0270, so 47 measured red at more than twice
    the level the clamp now drives it at. The crosstalk ratio read off that patch was
    quoted as a bound for exactly this reason. Derived, it cannot drift again.
    """
    from clamp_constants import MATRIX, RESPONSE_KNOTS
    from response_curve import make_knot_response, invert
    encode = invert(make_knot_response(RESPONSE_KNOTS))
    green_row = [MATRIX[i][1] for i in range(3)]   # CTM . (0,1,0)
    return tuple(round(encode(v) * 255.0) for v in (green_row[0], green_row[2]))


# What the 2026-08-23 crosstalk runs were taken at. Any file from that day is indexed by
# POSITION, so it still reads correctly, but its patches were these codes and not the
# derived ones — do not relabel those readings with today's numbers.
LEGACY_XT = (47, 53)


def crosstalk_patches(codes=None):
    """Patch order of patch-display.html crosstalkSet().

    Each dim channel is read alone and again beside full green, so subtracting gives its
    contribution in both states; the triple reproduces exactly what the panel is handed
    for sRGB green under the clamp. Pass `codes` to score a run taken at other levels.
    """
    xt_r, xt_b = codes if codes else crosstalk_codes()
    return [(255, 255, 255, "white 100%"), (0, 0, 0, "black"),
            (xt_r, 0, 0, f"R{xt_r} alone"), (0, 255, 0, "G255 alone"),
            (xt_r, 255, 0, f"R{xt_r} + G255"),
            (0, 0, xt_b, f"B{xt_b} alone"), (0, 255, xt_b, f"G255 + B{xt_b}"),
            (xt_r, 255, xt_b, f"R{xt_r} + G255 + B{xt_b}"),
            (0, 0, 0, "black (repeat)"), (255, 255, 255, "white 100% (repeat)")]


def _encode():
    from clamp_constants import RESPONSE_KNOTS
    from response_curve import make_knot_response, invert
    return invert(make_knot_response(RESPONSE_KNOTS))


def _drive(vec):
    from clamp_constants import MATRIX
    return [sum(MATRIX[i][j] * vec[j] for j in range(3)) for i in range(3)]


def secondary_codes():
    """The codes the clamp emits for cyan and yellow, all three channels of each.

    Unlike the green case, the bright channels here are NOT at full scale — cyan runs blue
    at 0.9156 and yellow runs red at 0.8784 — so a set that drove them at 255 would measure
    a panel state the clamp never produces. Every code below is what the matrix and the
    response curve actually ask for.
    """
    enc = _encode()
    code = lambda lin: max(0, min(255, round(enc(max(0.0, lin)) * 255)))  # noqa: E731
    return {"cyan": [code(v) for v in _drive((0.0, 1.0, 1.0))],
            "yellow": [code(v) for v in _drive((1.0, 1.0, 0.0))]}


def secondary_patches(codes=None):
    """Patch order of patch-display.html secondarySet().

    Answers two questions the green crosstalk set cannot. First, whether two channels at
    HIGH drive are additive: the 43-patch runs put every secondary 0.002-0.003 further from
    spec than a model built from the primaries predicts, including magenta, which holds no
    channel at the level the green-column boost touches — so the residual is probably not
    the dim-channel effect at all. Second, the dim-channel effect at these levels, which is
    the question section 25.4 left open for cyan and yellow.

    Each pair is measured alone and together, and the full triple reproduces exactly what
    the panel is handed for that secondary under the clamp.
    """
    c = codes or secondary_codes()
    cy, ye = c["cyan"], c["yellow"]
    return [(255, 255, 255, "white 100%"), (0, 0, 0, "black"),
            (ye[0], 0, 0, f"R{ye[0]} alone"),
            (0, ye[1], 0, f"G{ye[1]} alone"),
            (ye[0], ye[1], 0, f"R{ye[0]} + G{ye[1]}"),
            (0, 0, ye[2], f"B{ye[2]} alone"),
            (ye[0], ye[1], ye[2], "yellow as the clamp drives it"),
            (0, cy[1], 0, f"G{cy[1]} alone"),
            (0, 0, cy[2], f"B{cy[2]} alone"),
            (0, cy[1], cy[2], f"G{cy[1]} + B{cy[2]}"),
            (cy[0], 0, 0, f"R{cy[0]} alone"),
            (cy[0], cy[1], cy[2], "cyan as the clamp drives it"),
            (0, 0, 0, "black (repeat)"), (255, 255, 255, "white 100% (repeat)")]


# Every set the page can display, and the function that defines each one's patch order.
# The two drivers take their --set choices from here rather than repeating the list: a set
# added to the page and to this table used to still fail at the meter, with the session set
# up, because an argparse `choices` somewhere had never heard of it.
SETS = {
    "srgb": lambda: patches(),
    "p3": None,                      # defined on patch-display-p3.html, not here
    "shadow": lambda: shadow_patches(),
    "crosstalk": lambda: crosstalk_patches(),
    "secondary": lambda: secondary_patches(),
}


def set_names():
    return list(SETS)


def derived_codes():
    """Every drive level this tool derives from the shipped clamp, for the page check."""
    return {"crosstalk": list(crosstalk_codes()),
            "secondary": secondary_codes()["cyan"] + secondary_codes()["yellow"]}


def shadow_patches():
    """Patch order of patch-display.html shadowSet(). White brackets the run so the
    repeat is a drift check across it."""
    p = [(255, 255, 255, "white 100%"), (0, 0, 0, "black")]
    p += [(v, v, v, f"shadow {v}") for v in SHADOW]
    p += [(255, 255, 255, "white 100% (repeat)")]
    return p

D65 = (0.3127, 0.3290)
M_SRGB = ((0.4124564, 0.3575761, 0.1804375),
          (0.2126729, 0.7151522, 0.0721750),
          (0.0193339, 0.1191920, 0.9503041))

def srgb_to_xyz(rgb):
    def lin(v):
        c = v / 255.0
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = (lin(v) for v in rgb[:3])
    return tuple(100.0 * (m[0]*r + m[1]*g + m[2]*b) for m in M_SRGB)

def xyz_to_lab(xyz, white):
    def f(t):
        return t ** (1/3) if t > (6/29) ** 3 else t / (3 * (6/29) ** 2) + 4/29
    fx, fy, fz = (f(c / w) if w else 0.0 for c, w in zip(xyz, white))
    return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))

def xy(xyz):
    s = sum(xyz)
    return (xyz[0] / s, xyz[1] / s) if s else (0.0, 0.0)

def uv(x, y):
    d = -2*x + 12*y + 3
    return (4*x/d, 9*y/d) if d else (0.0, 0.0)

def de00(lab1, lab2):
    """CIEDE2000."""
    L1, a1, b1 = lab1
    L2, a2, b2 = lab2
    C1, C2 = math.hypot(a1, b1), math.hypot(a2, b2)
    Cb = (C1 + C2) / 2
    G = 0.5 * (1 - math.sqrt(Cb**7 / (Cb**7 + 25**7))) if Cb else 0.0
    a1p, a2p = (1 + G) * a1, (1 + G) * a2
    C1p, C2p = math.hypot(a1p, b1), math.hypot(a2p, b2)
    h1p = math.degrees(math.atan2(b1, a1p)) % 360 if (a1p or b1) else 0.0
    h2p = math.degrees(math.atan2(b2, a2p)) % 360 if (a2p or b2) else 0.0
    dLp = L2 - L1
    dCp = C2p - C1p
    if C1p * C2p == 0:
        dhp = 0.0
    elif abs(h2p - h1p) <= 180:
        dhp = h2p - h1p
    else:
        dhp = h2p - h1p - 360 if h2p > h1p else h2p - h1p + 360
    dHp = 2 * math.sqrt(C1p * C2p) * math.sin(math.radians(dhp) / 2)
    Lbp, Cbp = (L1 + L2) / 2, (C1p + C2p) / 2
    if C1p * C2p == 0:
        hbp = h1p + h2p
    elif abs(h1p - h2p) <= 180:
        hbp = (h1p + h2p) / 2
    elif h1p + h2p < 360:
        hbp = (h1p + h2p + 360) / 2
    else:
        hbp = (h1p + h2p - 360) / 2
    T = (1 - 0.17 * math.cos(math.radians(hbp - 30))
         + 0.24 * math.cos(math.radians(2 * hbp))
         + 0.32 * math.cos(math.radians(3 * hbp + 6))
         - 0.20 * math.cos(math.radians(4 * hbp - 63)))
    dth = 30 * math.exp(-(((hbp - 275) / 25) ** 2))
    Rc = 2 * math.sqrt(Cbp**7 / (Cbp**7 + 25**7)) if Cbp else 0.0
    Sl = 1 + (0.015 * (Lbp - 50) ** 2) / math.sqrt(20 + (Lbp - 50) ** 2)
    Sc = 1 + 0.045 * Cbp
    Sh = 1 + 0.015 * Cbp * T
    Rt = -math.sin(math.radians(2 * dth)) * Rc
    return math.sqrt((dLp/Sl)**2 + (dCp/Sc)**2 + (dHp/Sh)**2
                     + Rt * (dCp/Sc) * (dHp/Sh))

def read_log(path):
    out = []
    with open(path) as fh:
        for line in fh:
            f = line.split()
            if len(f) >= 4 and f[0].isdigit():
                out.append(tuple(float(v) for v in f[1:4]))
    return out

def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    rd = read_log(sys.argv[1])
    pl = patches()
    if len(rd) != len(pl):
        print(f"!! {len(rd)} readings but {len(pl)} patches — order is not trustworthy\n")
    n = min(len(rd), len(pl))

    white = rd[0]
    wx, wy = xy(white)
    print("=" * 68)
    print(f"WHITE POINT AND LUMINANCE")
    print("=" * 68)
    ux, uy = uv(wx, wy)
    rx, ry = uv(*D65)
    duv = math.hypot(ux - rx, uy - ry)
    k = (wx - 0.3320) / (0.1858 - wy)
    cct = 449*k**3 + 3525*k**2 + 6823.3*k + 5520.33
    print(f"  white luminance   {white[1]:.1f} cd/m2")
    print(f"  white xy          {wx:.4f}, {wy:.4f}   (D65 = {D65[0]}, {D65[1]})")
    print(f"  CCT               {cct:.0f} K")
    print(f"  delta u'v' vs D65 {duv:.4f}  ({'green' if uy > ry else 'magenta'})")
    if len(rd) > 18:
        rep = abs(rd[18][1] - white[1]) / white[1] * 100
        print(f"  repeatability     {rep:.2f}%  (white vs gray 100%, same patch, "
              f"{18} readings apart)")
    blk = rd[7]
    if blk[1] > 0:
        print(f"  black             {blk[1]:.4f} cd/m2   contrast {white[1]/blk[1]:.0f}:1")
    else:
        print(f"  black             0.0000 cd/m2   (at or below meter noise floor)")

    print()
    print("=" * 68)
    print("PRIMARIES AND SECONDARIES  (rendered chromaticity vs sRGB spec)")
    print("=" * 68)
    print(f"  {'patch':<20} {'measured xy':<18} {'sRGB spec xy':<18} {'d_xy':>8}")
    for i in range(1, 7):
        m = xy(rd[i])
        s = xy(srgb_to_xyz(pl[i]))
        d = math.hypot(m[0]-s[0], m[1]-s[1])
        print(f"  {pl[i][3]:<20} {m[0]:.4f}, {m[1]:.4f}   {s[0]:.4f}, {s[1]:.4f}   {d:8.4f}")

    print()
    print("=" * 68)
    print("GRAY RAMP  (gamma tracking and neutral drift)")
    print("=" * 68)
    print(f"  {'patch':<12} {'code':>5} {'Y rel':>8} {'target':>8} {'gamma':>7} {'d_uv vs white':>14}")
    wu = uv(wx, wy)
    for j, v in enumerate(GRAY):
        r = rd[8 + j]
        yrel = r[1] / white[1]
        tgt = (v / 255.0) ** 2.2
        if 0 < yrel < 1 and v not in (0, 255):
            gam = math.log(yrel) / math.log(v / 255.0)
        else:
            gam = float("nan")
        gu = uv(*xy(r)) if sum(r) else (0.0, 0.0)
        dd = math.hypot(gu[0]-wu[0], gu[1]-wu[1]) if sum(r) else float("nan")
        print(f"  gray {j*10:>3}%   {v:>5} {yrel:8.4f} {tgt:8.4f} {gam:7.2f} {dd:14.4f}")

    print()
    print("=" * 68)
    print("COLORCHECKER  (media-relative dE2000 vs sRGB)")
    print("=" * 68)
    des = []
    print(f"  {'patch':<22} {'dE00':>7}   {'dL*':>7} {'da*':>7} {'db*':>7}")
    for i in range(19, n):
        mlab = xyz_to_lab(rd[i], white)
        ref = srgb_to_xyz(pl[i])
        rlab = xyz_to_lab(ref, srgb_to_xyz((255, 255, 255)))
        d = de00(rlab, mlab)
        des.append((d, pl[i][3]))
        print(f"  {pl[i][3]:<22} {d:7.2f}   {mlab[0]-rlab[0]:7.2f} "
              f"{mlab[1]-rlab[1]:7.2f} {mlab[2]-rlab[2]:7.2f}")
    if des:
        vals = [d for d, _ in des]
        worst = max(des)
        print()
        print(f"  mean dE00   {sum(vals)/len(vals):.2f}")
        print(f"  max  dE00   {worst[0]:.2f}  ({worst[1]})")
        print(f"  patches over dE 2.0: {sum(1 for v in vals if v > 2)} of {len(vals)}")

if __name__ == "__main__":
    main()
