#!/usr/bin/env python3
"""The panel's tone response P, and its inverse — the curve the clamp's two 1-D stages carry.

DEGAMMA = P and GAMMA = P inverse, so grays pass through bit-exact and the CTM operates on
the light the panel actually emits rather than on sRGB's idea of it.

This lives on its own because three tools need it and none of them should own it:
derive-response.py builds the knots, analyze.py needs P inverse to work out which codes the
clamp emits for a given colour, and anything predicting a rendered colour needs P. A second
copy of a monotone spline is the kind of duplication that goes quietly stale — which is
exactly what the frozen crosstalk drive codes did.

    from response_curve import make_knot_response, invert
    P = make_knot_response(RESPONSE_KNOTS)
    code = invert(P)(linear)
"""

import math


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
