# The state this settled on — niri, warmth as a CTM, 2026-08-27

The end of a two-night chase. Operator's words on seeing it: *"Looks just like KDE. Looks
perfect."*

## What is running

| | |
|---|---|
| compositor | niri 26.04, patched (`srgb-clamp`), mode **`warm`** |
| gamut | **none** — no clamp. The panel runs native, ~1.107× sRGB |
| warmth | a **CTM**, not a gamma ramp. Row sums 1.0132 / 0.5091 / 0.1690 |
| matrix source | `~/.config/niri/srgb-clamp-matrix`, read on every apply |
| gamma ramp | identity — `gamma-hold` at 1.0/1.0/1.0, so it cannot stack |
| monitor | Custom, brightness **16**, contrast 70, sharpness 80 |

## Measured

| | white xy | CCT | cd/m² |
|---|---|---|---|
| **this state** | 0.4481, 0.4038 | 2818 K | **42.65** |
| KDE, the state the operator picked | 0.4468, 0.4026 | 2830 K | — |
| MacBook, lived (True Tone + Night Shift) | 0.4557, 0.4108 | 2762 K | 41.80 |

- **White vs KDE: Δu'v' 0.0007.** A just-noticeable difference is 0.002–0.004, so this is
  indistinguishable from the state that was chosen by eye.
- **White vs the MacBook: Δu'v' 0.0043**, right at the visible threshold.
- **Luminance vs the MacBook: +2.0%.** Below any threshold.
- ColorChecker against the KDE state: **mean ΔE00 1.37, max 2.81, 2 of 24 over threshold.**

## Why the matrix and not a ramp

The gamma-ramp attempt at the same white scored **3.99** against this same KDE reference, with
18 of 24 patches over threshold, and was reported as "strange colours" on sight. Every possible
multiplier triple was searched; the best reachable was 3.01. **A per-channel ramp cannot express
what KWin does** — its transform fits a 3×3 to a 1.7% median residual, so it is a matrix, and
the CTM stage the clamp patch already owned was the right place for it.

Result: 3.99 → **1.37** by changing where the arithmetic happens, not what it targets.

## The bug this shipped with, and what it cost

`Warm` was added to the mode table but not to `encodes_in_gamma_lut`, so the pipeline decoded
to linear, applied the CTM, and handed linear values to scanout with the gamma stage left as a
straight line. The panel applied its own gamma on top and the desktop came up very dark. It
compiled and ran. Caught by sampling the LUT: output tracked input where an encode curve should
have read 0.7357 at half scale. **Cost a rebuild and a second logout.**

## What is now cheap that was not

The matrix lives in a file read on every apply, so tuning is
`niri msg output DP-3 off && niri msg output DP-3 on` — seconds, no rebuild, no logout. Before
this, every constant change cost a full login because the patch's store path is baked into
niri's `ExecStart`. That single fact is what made the preceding two nights so slow.

## Left open, deliberately

**Both references move and ours does not.** The MacBook runs True Tone against the room and
Night Shift against the clock: measured at **5108 K / 63.9 cd/m² in daylight** and **2762 K /
41.8 at night**. This state is pinned to the night figures. It will read too warm and too dim
against a daytime Mac, by roughly 2300 K and 34%.

Closing that means deriving the matrix as a function of temperature rather than one fixed set
of constants, and driving it on a schedule. Not attempted.
