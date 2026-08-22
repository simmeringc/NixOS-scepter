#!/usr/bin/env python3
"""Compare the raw mic against the processed source, time-aligned.

Usage: mic-compare.py <raw.wav> <processed.wav>

Both files must be recorded simultaneously (mic-capture.sh does this), so the
two paths see the same input. The alignment is the point: the suppressor adds
latency and the two recorders do not start together, so comparing frame N to
frame N compares different moments and produces confident nonsense.

Speech frames are chosen from the RAW file and then applied to both, so the two
paths are always judged on the same moments.
"""

import sys

import miclib as m


def main(raw_path, pro_path):
    raw, rate = m.read_wav(raw_path)
    pro, _ = m.read_wav(pro_path)

    lag = m.find_lag(raw, pro, rate)
    who = "processed lags raw" if lag > 0 else "raw lags processed" if lag < 0 else "no offset"
    print(f"alignment: {who} by {abs(lag)} samples ({abs(1000 * lag / rate):.1f} ms)")
    if lag > 0:
        raw, pro = raw[lag:], pro[:len(pro) - lag]
    elif lag < 0:
        raw, pro = raw[:len(raw) + lag], pro[-lag:]
    n = min(len(raw), len(pro))
    raw, pro = raw[:n], pro[:n]

    er, ep = m.envelope_db(raw, rate), m.envelope_db(pro, rate)
    n = min(len(er), len(ep))
    er, ep = er[:n], ep[:n]
    thresh = m.percentile(er, 95) - 15
    speech = [i for i in range(n) if er[i] > thresh]
    quiet = [i for i in range(n) if er[i] <= thresh]
    if not speech or not quiet:
        sys.exit("no clear speech/silence split — was anyone talking?")
    print(f"speech in {100 * len(speech) / n:.0f}% of the take\n")

    print(f"{'':<24}{'speech':>10}{'peak':>10}{'gaps':>10}")
    for label, xs, env in (("raw (converter)", raw, er), ("processed", pro, ep)):
        sp = sum(env[i] for i in speech) / len(speech)
        gp = sum(env[i] for i in quiet) / len(quiet)
        print(f"{label:<24}{sp:10.2f}{m.db(max(abs(v) for v in xs)):10.2f}{gp:10.2f}")

    for label, xs in (("raw", raw), ("processed", pro)):
        clipped = sum(1 for v in xs if abs(v) >= 0.999)
        peak = m.db(max(abs(v) for v in xs))
        print(f"\n{label:<11} {clipped:>5} samples at full scale, "
              f"peak {peak:+7.2f} dBFS, headroom {-peak:.1f} dB")

    att = sorted(ep[i] - er[i] for i in speech)
    print("\nwhat the chain does to speech (negative = quieter):")
    for q in (5, 25, 50, 75, 95):
        print(f"   p{q:<3} {m.percentile(att, q):7.2f} dB")
    print("   a tight spread here means a level change, which fixed makeup gain can")
    print("   correct; a wide one means the suppressor is reshaping the voice.")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
