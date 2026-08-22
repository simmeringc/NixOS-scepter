#!/usr/bin/env python3
"""WAV reading and the small amount of DSP the mic tools need.

Imported as `miclib`, so this filename is a Python identifier and keeps that
case rather than the repo's kebab default. Shared by mic-levels.py and
mic-compare.py.

Standard library only, deliberately. These tools exist to be run years from now
on a machine whose environment nobody remembers, and a measurement tool that
needs a dependency solved first is a tool that does not get run.
"""

import cmath
import math
import struct

FULL_SCALE = 1.0


def read_wav(path):
    """Return (samples, rate) for the first channel. Handles 16-bit PCM and
    32-bit float, because pw-record writes float and Python's own `wave` module
    refuses format tag 3.

    Float matters: at the levels this chain reaches, a processed capture
    quantises to literal zeros in 16-bit and every reading below the noise floor
    reads as -inf.
    """
    b = open(path, "rb").read()
    if b[:4] != b"RIFF" or b[8:12] != b"WAVE":
        raise ValueError(f"{path}: not a RIFF/WAVE file")
    i, fmt, data = 12, None, None
    while i + 8 <= len(b):
        cid, size = b[i:i + 4], struct.unpack("<I", b[i + 4:i + 8])[0]
        body = b[i + 8:i + 8 + size]
        if cid == b"fmt ":
            fmt = struct.unpack("<HHIIHH", body[:16])
        elif cid == b"data":
            data = body
        i += 8 + size + (size & 1)
    if fmt is None or data is None:
        raise ValueError(f"{path}: missing fmt or data chunk")
    tag, channels, rate, _, _, bits = fmt
    if tag == 3 and bits == 32:
        vals = list(struct.unpack(f"<{len(data) // 4}f", data))
    elif tag == 1 and bits == 16:
        vals = [s / 32768.0 for s in struct.unpack(f"<{len(data) // 2}h", data)]
    else:
        raise ValueError(f"{path}: unhandled format tag {tag}, {bits}-bit")
    return vals[::channels], rate


def db(v):
    return 20 * math.log10(v) if v > 0 else float("-inf")


def rms(xs):
    return math.sqrt(sum(x * x for x in xs) / len(xs)) if xs else 0.0


def frames(xs, rate, seconds=0.03):
    n = max(1, int(seconds * rate))
    return [xs[i:i + n] for i in range(0, len(xs) - n + 1, n)]


def envelope_db(xs, rate, seconds=0.03):
    """Per-frame RMS in dBFS. The shape of this is what separates steady noise
    (flat) from speech (bursty)."""
    return [db(rms(f)) for f in frames(xs, rate, seconds)]


def percentile(xs, p):
    if not xs:
        return float("nan")
    s = sorted(xs)
    k = (len(s) - 1) * p / 100.0
    lo = int(math.floor(k))
    hi = min(lo + 1, len(s) - 1)
    return s[lo] + (s[hi] - s[lo]) * (k - lo)


def _fft(xs):
    """Iterative radix-2 FFT. Input is zero-padded to a power of two."""
    n = 1
    while n < len(xs):
        n <<= 1
    a = [complex(v, 0.0) for v in xs] + [0j] * (n - len(xs))
    j = 0
    for i in range(1, n):
        bit = n >> 1
        while j & bit:
            j ^= bit
            bit >>= 1
        j |= bit
        if i < j:
            a[i], a[j] = a[j], a[i]
    length = 2
    while length <= n:
        ang = -2 * math.pi / length
        wl = cmath.exp(complex(0, ang))
        for i in range(0, n, length):
            w = 1 + 0j
            for k in range(i, i + length // 2):
                u, v = a[k], a[k + length // 2] * w
                a[k], a[k + length // 2] = u + v, u - v
                w *= wl
        length <<= 1
    return a


BANDS = [(20, 60), (60, 125), (125, 250), (250, 500), (500, 1000),
         (1000, 2000), (2000, 4000), (4000, 8000), (8000, 16000)]


def band_energy_db(xs, rate, size=2048, keep=None):
    """Median per-band energy in dB across Hann-windowed frames.

    Median rather than mean so one door slam does not become the spectrum.
    `keep` is an optional predicate on frame index, used to restrict the
    analysis to speech frames.
    """
    win = [0.5 - 0.5 * math.cos(2 * math.pi * i / (size - 1)) for i in range(size)]
    mags = []
    for idx, start in enumerate(range(0, len(xs) - size + 1, size)):
        if keep is not None and not keep(idx):
            continue
        spec = _fft([xs[start + i] * win[i] for i in range(size)])
        mags.append([abs(c) for c in spec[:size // 2 + 1]])
    if not mags:
        return {}
    med = [percentile([m[k] for m in mags], 50) for k in range(len(mags[0]))]
    out = {}
    for lo, hi in BANDS:
        klo, khi = int(lo * size / rate), int(hi * size / rate)
        sel = med[klo:max(khi, klo + 1)]
        out[(lo, hi)] = db(math.sqrt(sum(v * v for v in sel)) / (size / 2)) if sel else float("-inf")
    return out


def find_lag(a, b, rate, seconds=0.005):
    """Samples by which `b` lags `a`, from correlating their energy envelopes.

    Envelopes rather than waveforms because the suppressor rewrites the
    waveform. Without this the two paths are compared at different moments and
    the result is noise: an uncorrected comparison of this chain read as 16 dB
    of variance and claimed the loudest speech was attenuated hardest.
    """
    w = max(1, int(seconds * rate))
    ea = [rms(f) for f in frames(a, rate, seconds)]
    eb = [rms(f) for f in frames(b, rate, seconds)]
    n = min(len(ea), len(eb))
    ea, eb = ea[:n], eb[:n]

    def norm(e):
        m = sum(e) / len(e)
        s = math.sqrt(sum((v - m) ** 2 for v in e) / len(e)) or 1.0
        return [(v - m) / s for v in e]

    ea, eb = norm(ea), norm(eb)
    span = min(n - 1, int(1.0 / seconds))  # search +/- 1 second
    best, best_lag = -1e30, 0
    for lag in range(-span, span + 1):
        acc = cnt = 0
        for i in range(n):
            j = i + lag
            if 0 <= j < n:
                acc += ea[i] * eb[j]
                cnt += 1
        if cnt:
            score = acc / cnt
            if score > best:
                best, best_lag = score, lag
    return -best_lag * w
