#!/usr/bin/env python3
"""The live clamp constants, read from the patch rather than copied out of it.

Every analysis tool here needs the matrix the compositor is actually running. Copying the
nine words into each tool worked until the matrix was re-derived, at which point the
copies kept answering with the old one — silently, and in the "what the clamp renders
today" column of a report, which is exactly where a stale number is indistinguishable
from a measurement.

So there is one source: `niri-srgb-clamp.patch`. It is the file the build consumes, so if
this parses it, the numbers are what got built.

    from clamp_constants import GAMUT, MATRIX, WHITE_SCALES, RESPONSE_KNOTS
"""

import re
from pathlib import Path

PATCH = (Path(__file__).resolve().parents[3]
         / "modules/features/desktop/niri/srgb-clamp/niri-srgb-clamp.patch")


def _s31_32(word):
    """S31.32 sign-magnitude, the DRM CTM format."""
    v = (word & 0x7FFFFFFFFFFFFFFF) / 2**32
    return -v if word >> 63 else v


def _parse():
    text = PATCH.read_text()

    body = text.split("const GAMUT: [u64; 9] = [", 1)
    if len(body) != 2:
        raise RuntimeError(f"no GAMUT array in {PATCH}")
    words = [int(w, 16) for w in
             re.findall(r"0x([0-9a-fA-F_]+)", body[1].split("];", 1)[0].replace("_", ""))]
    if len(words) != 9:
        raise RuntimeError(f"expected 9 GAMUT words in {PATCH}, found {len(words)}")
    matrix = [[_s31_32(words[3 * i + j]) for j in range(3)] for i in range(3)]

    knots_src = text.split("const RESPONSE_KNOTS:", 1)
    knots = []
    if len(knots_src) == 2:
        knots = [(float(a), float(b)) for a, b in
                 re.findall(r"\(\s*([0-9.]+)\s*,\s*([0-9.]+)\s*\)",
                            knots_src[1].split("];", 1)[0])]
    return words, matrix, [sum(r) for r in matrix], knots


GAMUT, MATRIX, WHITE_SCALES, RESPONSE_KNOTS = _parse()

if __name__ == "__main__":
    print(f"  from {PATCH}\n")
    for i in range(3):
        print("   " + "  ".join(f"{MATRIX[i][j]:+.6f}" for j in range(3))
              + f"     sum {WHITE_SCALES[i]:.6f}")
    print(f"\n  {len(RESPONSE_KNOTS)} response knots, "
          f"first interior {RESPONSE_KNOTS[1] if len(RESPONSE_KNOTS) > 1 else '—'}")
