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

## Carried to niri — derived, not re-metered

Transferring the liked KDE state to niri needs a different OSD, because KWin's night light
BOOSTS red (x1.2747, clipping above 0.784 input) while `gamma-hold` can only attenuate.
Normalising to the same chromaticity without clipping gives **1.0 / 0.7329 / 0.4536**, which
costs light KWin was making back.

Derived from records already on disk rather than a new session:

- A luminance model over the panel's own `RESPONSE_KNOTS`, weighted by the measured channel
  luminances (R 0.2336, G 0.6890, B 0.0774 from `../kde-no-nightlight/`).
- **Validated against §32 state D**, a metered niri warm state: model 0.5315 against a measured
  0.5322. **0.1% off**, so the model is trustworthy for this mechanism.
- New warmth keeps **0.5994** of raw. §32 state C puts raw at **83.37 cd/m² at OSD 21**, so the
  new warmth gives 49.97 there. Hitting 41.80 needs 0.8365 of that.
- The recorded ladder (`../../2026-08-21_lived-white-match.md`: 18=69.9, 20=74.4, 21=77.4,
  32=100.9) runs at 3.23%/step near 20. **-> OSD 16.**

**The model does NOT fit KWin's night light** (predicts 0.8541, measured 0.6058) and was not
used for it. The mismatch is unexplained and is left as an open question about what else KWin
does to luminance; it does not affect the niri figure, which is validated directly.

## niri clamp-off IS KDE-no-correction, and this was already on record

| | white | CCT | cd/m² |
|---|---|---|---|
| niri, clamp OFF, warm OFF (§32 state C, 2026-08-26) | 0.3169, 0.3193 | 6338 K | 83.37 |
| KDE, no correction (2026-08-27) | 0.3172, 0.3193 | 6320 K | 83.54 |

**0.0003 in x, zero in y, 18 K, 0.2% luminance.** The same state, measured on two nights
under two compositors.

The operator reported that niri "looks tealed out no matter what I do". Every niri state ever
put in front of them had the **clamp on**. State C was metered on 2026-08-26 and never once
looked at. The claim that KDE was doing something niri could not was never true, and the
measurement disproving it predated the claim.
