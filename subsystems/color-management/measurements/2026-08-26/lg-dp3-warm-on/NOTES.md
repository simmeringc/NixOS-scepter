# LG DP-3 — 2026-08-26, the warm layer ON, and the same run with it corrected

The measurement that had never been taken. Every ColorChecker set before this one was run
with the warm layer **off**, so the layer had only ever been verified at its white point.

Two runs, minutes apart, same panel, same sensor placement, same white:

| | white xy | cd/m² | dir |
|---|---|---|---|
| shipped `gamma-hold` — multiply in **encoded** space | 0.4552, 0.4106 | 42.0 | this directory |
| `gamma-linear` — scale **linear light** | 0.4551, 0.4103 | 42.0 | `../lg-dp3-warm-linear/` |

Both land the lived white (target 0.4557, 0.4108 at 41.8). White is not where they differ, and
was never expected to be — it is the one point the two constructions agree on by definition.

## The raw ColorChecker number is meaningless here, and this is the trap

`01-analysis.txt` reports **mean ΔE00 7.58, 21 of 24 over threshold** for the shipped layer.
That number is very nearly all artefact. The metric converts to Lab by dividing XYZ by the
measured white, which is a crude chromatic adaptation, and it falls apart at a white this far
from D65 (Δu'v' 0.0849).

**A mathematically perfect warm display, scored the same way, gets 7.32.** Any reading of the
raw figure as "the warm state is catastrophically inaccurate" is wrong.

Black floor is not a factor either: subtracting it moves 7.58 → 7.16.

## Scored against a modelled ideal instead

Reference: the cold run's measured primaries (`../lg-dp3-sharp100/`, which measured 1.00
against the sRGB spec), scaled per channel in linear light to land the same warm white.

| | mean | max | over 2.0 |
|---|---|---|---|
| shipped, encoded multiply | **2.90** | 6.27 | 20/24 |
| corrected, linear-light scale | **3.10** | 7.28 | 16/24 |

**The correction made it worse, and worse on exactly the patches it was supposed to help:**

| patch | encoded | linear |
|---|---|---|
| CC12 orange yellow | 6.27 | 7.28 |
| CC07 orange | 6.26 | 7.26 |
| CC16 yellow | 5.70 | 6.36 |
| CC11 yellow green | 5.27 | 5.73 |
| CC15 red | 4.14 | 5.22 |

## What this settles

**§36 is refuted.** The encoded-space multiply is not the defect. If it were, `gamma-linear`
would have scored near zero against a model built on the same assumption, and it scored worse
than the thing it replaced. **Do not ship `gamma-linear.c`.**

**And the 2.90 is not established as a display error.** Both implementations sit ~3 from the
modelled ideal while differing from each other, which is the signature of a **bad model**, not
of two coincidentally similar defects. The likely gap: the ramp is composed into the clamp's
GAMMA_LUT (`lut[i] = ramp[OETF(i)]`), so it does not act on a signal this model describes
correctly. **Nothing further should be built on that model.**

## What the warm state's accuracy actually needs

A reference that requires no model of our own pipeline: **the same panel driven by the Mac in
its lived state — True Tone ON, Night Shift ON.** Two measurements of one panel, both warm,
both as actually used. That is also the exact comparison behind the original report, and it
has never been run. The §35 Mac→LG session is not it: that was the Mac with everything off.

| File | Contents |
|---|---|
| `00-srgb-patches.txt` | 43 patches, warm layer ON as shipped |
| `01-analysis.txt` | standard analysis — read the caveat above before quoting its ΔE00 |
| `../lg-dp3-warm-linear/` | the same 43 with the corrected ramp swapped in |
