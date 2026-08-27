# Brightness matched to the MacBook — 2026-08-27

The one axis that is fully under our control and independent of gamut, white point and
compositor. Closed-loop: set the OSD, meter the white, repeat.

## Target

The MacBook has **two** lived luminances, and they are 53% apart:

| MacBook state | white |
|---|---|
| True Tone on, evening Night Shift on (`2026-08-20/macbook/01`) | **41.80 cd/m²** |
| True Tone on, daytime (`2026-08-16/macbook/05-truetone`) | 63.88 cd/m² |
| all warmth off (`2026-08-16/macbook/00`) | 69.84 cd/m² |

Matched to the **evening** figure, because that is the state the operator was comparing
against at the time (~01:45).

## The loop

| LG OSD `0x10` | measured white | vs 41.80 |
|---|---|---|
| 21 (as found, KDE + night light 3100 K) | 50.61 | **+21.1%** |
| 16 | 42.95 | +2.7% |
| **15** | **41.97** | **+0.4%** |

**Settled at OSD 15.** 0.4% is far below the visible threshold for luminance.

## Conditions this number depends on

Measured under **KDE with night light active at 3100 K**, which costs light. The same OSD
value under a different warmth state gives a different luminance — at OSD 21 the clean
(no warmth) state measured 83.54 against 50.61 warm, so warmth is worth roughly 40% here.

**So OSD 15 is not a portable setting.** It matches the evening MacBook *given this
warmth*. Change the warmth, or move to niri's warm layer, and it must be re-derived.

## The unfixed half

The MacBook's brightness moves — True Tone tracks the room, Night Shift tracks the clock.
Ours does not. This matches the evening and will read ~34% too dim against the daytime
MacBook (41.97 against 63.88). Same shape of problem as the white point: their reference
is a moving target and ours is pinned.
