#!/usr/bin/env python3
"""Bake the srgb-clamp warm CTM into a copy of an XCursor theme.

WHY THIS EXISTS: the NVIDIA hardware cursor plane joins the CRTC colour pipeline
PART WAY THROUGH. Everything niri renders goes through DEGAMMA -> CTM ->
GAMMA_LUT and lands warm. The pointer misses DEGAMMA and the CTM, which is where
the whole warm white lives, and lands neutral -- so its white outline reads as a
cold white hole in a warm desktop. Pre-transforming the bitmaps by the stages it
misses puts the pointer back in agreement at zero runtime cost. The alternative
(niri's `disable-cursor-plane`) buys the same result by compositing the pointer,
which costs a repaint per pointer move and pins pointer motion to the frame
cadence -- 16.7 ms on DP-3.

WHICH STAGES IT MISSES IS THE WHOLE DESIGN, AND THE FIRST ANSWER WAS WRONG. The
bake shipped on 2026-08-28 assumed the plane missed all three and therefore
applied `panel_encode` itself. It does not miss GAMMA_LUT: the pointer went out
already encoded, the OLUT encoded it a SECOND time, and white landed at roughly
(255, 220, 169) instead of the desktop's (255, 186, 106) -- lighter than
everything around it, reported as still bright white. So the bake stops one
stage short and hands the plane a LINEAR value for the OLUT to encode.

For each channel of each pixel, in straight (un-premultiplied) colour:

    v' = clamp( M . panel_decode(v) )          # GAMMA_LUT supplies the encode

`panel_decode` is a PORT of the identically named function in
srgb-clamp/niri-srgb-clamp.patch and must stay one: if the two stop agreeing,
the pointer stops matching the desktop and nothing errors. `panel_encode` is no
longer part of the transform and is kept only to verify that port -- inverting
decode across the whole 8-bit domain is what pins the curve. Both are checked
against the patch's own RESPONSE_KNOTS at build time (see check_port below), so
a drift in the knots fails the build instead of shipping a mismatched pointer.

STORING LINEAR IN 8 BITS IS THE COST, and it is small here. The OLUT expands the
darks again, so quantisation shows up as at most a code or two in the near-black
end of the antialiased fringe, against a bitmap that is overwhelmingly flat black
and flat white. Black is a fixed point either way.

M is read from a file in the same nine-float format as the runtime
~/.config/niri/srgb-clamp-matrix, and a copy is written into the built theme as
`warm-matrix` so the baked value can be diffed against the live one.
"""

import math
import os
import struct
import sys

IMAGE_CHUNK = 0xFFFD0002

# --- ported from niri-srgb-clamp.patch; keep byte-for-byte in step -----------

RESPONSE_KNOTS = [
    (0.000000000, 0.000000000),
    (0.101960784, 0.006987761),
    (0.200000000, 0.027170667),
    (0.301960784, 0.068063603),
    (0.400000000, 0.130404839),
    (0.501960784, 0.219041342),
    (0.600000000, 0.326326581),
    (0.701960784, 0.464979875),
    (0.800000000, 0.619212816),
    (0.901960784, 0.804614719),
    (1.000000000, 1.000000000),
]

# Fritsch-Carlson slopes over the interior knots in log-log space, computed once
# rather than per call (the Rust rebuilds them each time; the result is the same).
_N = len(RESPONSE_KNOTS) - 1
_XS = [math.log(RESPONSE_KNOTS[i + 1][0]) for i in range(_N)]
_YS = [math.log(RESPONSE_KNOTS[i + 1][1]) for i in range(_N)]
_H = [_XS[i + 1] - _XS[i] for i in range(_N - 1)]
_DELTA = [(_YS[i + 1] - _YS[i]) / _H[i] for i in range(_N - 1)]
_M = [0.0] * _N
_M[0] = _DELTA[0]
_M[_N - 1] = _DELTA[_N - 2]
for _i in range(1, _N - 1):
    if _DELTA[_i - 1] * _DELTA[_i] <= 0.0:
        _M[_i] = 0.0
    else:
        _w1 = 2.0 * _H[_i] + _H[_i - 1]
        _w2 = _H[_i] + 2.0 * _H[_i - 1]
        _M[_i] = (_w1 + _w2) / (_w1 / _DELTA[_i - 1] + _w2 / _DELTA[_i])


def panel_decode(s):
    """Encoded -> linear, through the panel's own measured tone response."""
    if s <= 0.0:
        return 0.0
    if s >= 1.0:
        return 1.0
    x = math.log(s)
    # Below the lowest measured knot the lowest segment's slope continues.
    if x <= _XS[0]:
        return math.exp(_YS[0] + _M[0] * (x - _XS[0]))
    lo, hi = 0, _N - 1
    while hi - lo > 1:
        mid = (lo + hi) // 2
        if _XS[mid] <= x:
            lo = mid
        else:
            hi = mid
    hseg = _XS[hi] - _XS[lo]
    t = (x - _XS[lo]) / hseg
    t2, t3 = t * t, t * t * t
    return math.exp(
        (2.0 * t3 - 3.0 * t2 + 1.0) * _YS[lo]
        + (t3 - 2.0 * t2 + t) * hseg * _M[lo]
        + (-2.0 * t3 + 3.0 * t2) * _YS[hi]
        + (t3 - t2) * hseg * _M[hi]
    )


def panel_encode(l):
    """Linear -> encoded. The patch's exact bisection: 40 halvings of [0,1]."""
    if l <= 0.0:
        return 0.0
    if l >= 1.0:
        return 1.0
    lo, hi = 0.0, 1.0
    for _ in range(40):
        mid = 0.5 * (lo + hi)
        if panel_decode(mid) < l:
            lo = mid
        else:
            hi = mid
    return 0.5 * (lo + hi)


# ---------------------------------------------------------------------------


def check_port():
    """Fail the build if the port stopped being one.

    Two properties pin it: the curve must reproduce every measured knot, and
    encode must invert decode across the whole 8-bit domain. Both hold to well
    under a 16-bit LUT step when the port is faithful, so the thresholds here
    only fire on a real divergence, not on float noise.

    The round trip is the reason panel_encode still exists. It is no longer part
    of the transform -- GAMMA_LUT applies the encode to the cursor plane itself
    -- but inverting decode over all 256 inputs is a far stronger check on the
    ported curve than the eleven knots alone, so it stays as a verifier.
    """
    worst_knot = max(abs(panel_decode(s) - l) for s, l in RESPONSE_KNOTS)
    worst_trip = max(abs(panel_encode(panel_decode(v / 255.0)) - v / 255.0)
                     for v in range(256))
    if worst_knot > 1e-12:
        raise SystemExit(f"response curve misses its knots by {worst_knot:.2e}")
    if worst_trip > 1e-9:
        raise SystemExit(f"encode is not decode's inverse: {worst_trip:.2e}")
    return worst_knot, worst_trip


def parse_matrix(text):
    """Nine floats, row-major. Comments are stripped BEFORE tokenising.

    Same trap the patch's matrix_override() documents: taking every token that
    parses as a number counts a decimal inside a comment as a tenth value and
    silently rejects the file. Strip first.
    """
    vals = []
    for line in text.splitlines():
        for tok in line.split("#")[0].split():
            try:
                vals.append(float(tok))
            except ValueError:
                pass
    if len(vals) != 9:
        raise SystemExit(f"matrix needs 9 floats, got {len(vals)}")
    return [vals[0:3], vals[3:6], vals[6:9]]


def make_pixel_transform(m):
    """BGRA premultiplied -> BGRA premultiplied, memoised on the input pixel.

    Cursor bitmaps are overwhelmingly black, white and the greys between, so the
    cache collapses ~1.7M pixel transforms into a few thousand curve
    evaluations. Without it the bisection in panel_encode dominates the build.
    """
    cache = {}

    def transform(bgra):
        out = cache.get(bgra)
        if out is not None:
            return out
        b, g, r, a = bgra
        if a == 0:
            cache[bgra] = bgra
            return bgra
        # Un-premultiply: the matrix acts on straight colour, not on colour that
        # has already been scaled by alpha.
        inv = 1.0 / a
        lin = [
            panel_decode(min(1.0, r * inv)),
            panel_decode(min(1.0, g * inv)),
            panel_decode(min(1.0, b * inv)),
        ]
        warm = []
        for row in m:
            v = row[0] * lin[0] + row[1] * lin[1] + row[2] * lin[2]
            # Clamp and stop. The hardware clamps the CTM result before the
            # GAMMA stage -- match it, or the negative off-diagonal terms wrap
            # instead of clipping. No panel_encode here: GAMMA_LUT is the one
            # stage the cursor plane DOES see, so it supplies the encode. Adding
            # it back applies it twice and washes the pointer out to white.
            warm.append(min(1.0, max(0.0, v)))
        # Re-premultiply. round(), not truncation, which would drift every
        # value down by up to a code and lighten nothing but darken everything.
        rr, gg, bb = (min(a, round(c * a)) for c in warm)
        out = (bb, gg, rr, a)
        cache[bgra] = out
        return out

    return transform, cache


def warm_file(src, dst, transform):
    """Rewrite the pixel payloads in place; every other byte is copied through.

    Transforming in place rather than rebuilding the container means the TOC,
    the chunk headers, the hotspots and the animation delays cannot be got
    wrong -- the output differs from the input only where pixels live.
    """
    data = bytearray(open(src, "rb").read())
    if bytes(data[:4]) != b"Xcur":
        raise ValueError(f"{src}: not an XCursor file")
    hdr, _version, ntoc = struct.unpack_from("<III", data, 4)
    images = 0
    for i in range(ntoc):
        ctype, _sub, pos = struct.unpack_from("<III", data, hdr + i * 12)
        if ctype != IMAGE_CHUNK:
            continue
        chunk_hdr = struct.unpack_from("<I", data, pos)[0]
        w, h = struct.unpack_from("<II", data, pos + 16)
        off = pos + chunk_hdr
        for p in range(w * h):
            q = off + p * 4
            data[q:q + 4] = bytes(transform(tuple(data[q:q + 4])))
        images += 1
    open(dst, "wb").write(bytes(data))
    return images


def main():
    src_theme, matrix_file, out_dir, theme_name = sys.argv[1:5]

    worst_knot, worst_trip = check_port()
    print(f"port check: knots to {worst_knot:.1e}, round trip to {worst_trip:.1e}")

    matrix_text = open(matrix_file).read()
    m = parse_matrix(matrix_text)
    transform, cache = make_pixel_transform(m)

    src_cursors = os.path.join(src_theme, "cursors")
    dst_cursors = os.path.join(out_dir, "cursors")
    os.makedirs(dst_cursors, exist_ok=True)

    files = symlinks = images = 0
    for name in sorted(os.listdir(src_cursors)):
        src = os.path.join(src_cursors, name)
        dst = os.path.join(dst_cursors, name)
        # Most entries in a cursor theme are aliases (left_ptr -> default, and
        # 60 others). Recreate the link so the aliases stay aliases instead of
        # becoming 63 independent copies.
        if os.path.islink(src):
            os.symlink(os.readlink(src), dst)
            symlinks += 1
            continue
        images += warm_file(src, dst, transform)
        files += 1

    if files == 0:
        raise SystemExit(f"{src_cursors}: no cursor files found")

    with open(os.path.join(out_dir, "index.theme"), "w") as f:
        f.write("[Icon Theme]\n")
        f.write(f"Name={theme_name}\n")
        f.write("Comment=Adwaita, warmed to match the srgb-clamp CTM\n")

    # The matrix this theme was baked with, so the shipped value can be diffed
    # against the live ~/.config/niri/srgb-clamp-matrix without a rebuild.
    with open(os.path.join(out_dir, "warm-matrix"), "w") as f:
        f.write(matrix_text)

    print(f"{files} cursor files ({images} images), {symlinks} aliases, "
          f"{len(cache)} distinct pixels")


if __name__ == "__main__":
    main()
