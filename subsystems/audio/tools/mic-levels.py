#!/usr/bin/env python3
"""Level and spectrum of one capture.

Usage: mic-levels.py <capture.wav> [...]

Reports overall RMS, peak, how steady the signal is, and per-band energy.
Levels only: no audio is played back, transcribed or copied anywhere.

Reading it: an idle mic should sit near -70 dBFS or below and show a tight
envelope. A wide envelope spread means the take has content in it, not just
noise, so it is not a noise-floor measurement however much it looks like one.
"""

import sys

import miclib as m


def main(path):
    xs, rate = m.read_wav(path)
    env = m.envelope_db(xs, rate)
    p5, p50, p95 = (m.percentile(env, q) for q in (5, 50, 95))
    print(f"\n=== {path} === {rate} Hz, {len(xs) / rate:.2f} s")
    print(f"  RMS {m.db(m.rms(xs)):7.2f} dBFS     peak {m.db(max(abs(v) for v in xs)):7.2f} dBFS")
    print(f"  envelope  p5 {p5:7.2f}   median {p50:7.2f}   p95 {p95:7.2f}   spread {p95 - p5:5.2f} dB")
    clipped = sum(1 for v in xs if abs(v) >= 0.999)
    print(f"  samples at full scale: {clipped}"
          f"    headroom {-m.db(max(abs(v) for v in xs)):.1f} dB")
    print("  band energy (median):")
    for (lo, hi), val in m.band_energy_db(xs, rate).items():
        bar = "#" * max(0, int((val + 100) / 3))
        print(f"    {lo:>5}-{hi:<5} Hz  {val:7.1f} dB  {bar}")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    for p in sys.argv[1:]:
        main(p)
