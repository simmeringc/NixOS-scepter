#!/usr/bin/env python3
"""Score the secondary set: are two bright channels additive, and is the dim one starved?

The 43-patch runs put every secondary 0.002-0.003 further from spec than a model built from
the primaries predicts. Magenta is the tell: it holds nothing at the drive level the green
column touches, so the dim-channel crosstalk that explains green cannot explain magenta, and
whatever is left is common to all three.

The obvious remaining candidate is that this panel is not additive when two channels are
both near full. Only R+G+B at full white was ever checked (d_xy 0.0009), and that is a
different question — white is the one case where all three are up together, and a
three-channel sum can be additive while a two-channel one is not.

So each secondary is measured as: each bright channel alone, the two together, the dim
channel alone, and the full triple exactly as the clamp drives it.

    ./analyze-secondary.py <run.txt>
"""

import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import analyze as _analyze  # noqa: E402

SRGB = {"yellow": (0.4193, 0.5052), "cyan": (0.2247, 0.3288)}


def xy(v):
    s = sum(v)
    return (v[0] / s, v[1] / s) if s else (0.0, 0.0)


def dxy(a, b):
    return ((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2) ** 0.5


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    path = Path(sys.argv[1])
    codes = None
    if "--codes" in sys.argv:
        raw = sys.argv[sys.argv.index("--codes") + 1].split(",")
        codes = {"cyan": [int(v) for v in raw[:3]],
                 "yellow": [int(v) for v in raw[3:6]]}

    raw = {}
    for line in path.read_text().splitlines():
        f = line.split("\t")
        if len(f) >= 4 and f[0].strip().isdigit():
            raw[int(f[0])] = [float(v) for v in f[1:4]]

    order = _analyze.secondary_patches(codes)
    missing = [i for i in range(1, len(order) + 1) if i not in raw]
    if missing:
        sys.exit(f"{path}: missing readings {missing} — is this a secondary run?")

    black = raw[2]
    sub = lambda v: [v[i] - black[i] for i in range(3)]          # noqa: E731
    by = {}
    for i, (r, g, b, name) in enumerate(order, start=1):
        by[name] = sub(raw[i])

    print(f"\n=== {path.name} ===")
    w, wr = raw[1], raw[len(order)]
    print(f"  white {w[1]:.3f} -> {wr[1]:.3f} cd/m2 across the run "
          f"({(wr[1]/w[1]-1)*100:+.2f}%), black {black[1]:.4f}")

    c = codes or _analyze.secondary_codes()
    cy, ye = c["cyan"], c["yellow"]

    for label, parts, triple, dim_name in (
        ("yellow", (f"R{ye[0]} alone", f"G{ye[1]} alone", f"R{ye[0]} + G{ye[1]}"),
         "yellow as the clamp drives it", f"B{ye[2]} alone"),
        ("cyan", (f"G{cy[1]} alone", f"B{cy[2]} alone", f"G{cy[1]} + B{cy[2]}"),
         "cyan as the clamp drives it", f"R{cy[0]} alone"),
    ):
        a, b, pair = (by[parts[0]], by[parts[1]], by[parts[2]])
        summed = [a[i] + b[i] for i in range(3)]
        print(f"\n  --- {label} ---")
        print(f"  two bright channels, alone summed vs measured together:")
        print(f"     summed   {summed[0]:8.3f} {summed[1]:8.3f} {summed[2]:8.3f}   "
              f"{xy(summed)[0]:.4f},{xy(summed)[1]:.4f}")
        print(f"     together {pair[0]:8.3f} {pair[1]:8.3f} {pair[2]:8.3f}   "
              f"{xy(pair)[0]:.4f},{xy(pair)[1]:.4f}")
        print(f"     d_xy {dxy(xy(summed), xy(pair)):.4f}   "
              f"luminance ratio {pair[1]/summed[1]:.4f}")

        dim_alone = by[dim_name]
        full = by[triple]
        dim_beside = [full[i] - pair[i] for i in range(3)]
        ratio = dim_beside[1] / dim_alone[1] if dim_alone[1] else float("nan")
        print(f"  the dim channel, alone vs beside the pair:")
        print(f"     alone    {dim_alone[1]:8.4f} cd/m2")
        print(f"     beside   {dim_beside[1]:8.4f} cd/m2   ratio {ratio:.4f}")

        print(f"  the full triple, which is what the panel is handed for {label}:")
        print(f"     measured {xy(full)[0]:.4f},{xy(full)[1]:.4f}   "
              f"d_xy from sRGB {label} {dxy(xy(full), SRGB[label]):.4f}")

    print("\n  Reading it: a two-channel luminance ratio near 1.000 and d_xy near 0 means\n"
          "  the panel is additive there and the secondary residual is NOT this. A dim\n"
          "  ratio well under 1 is the same starvation the green set found, at these\n"
          "  levels.\n")


if __name__ == "__main__":
    main()
