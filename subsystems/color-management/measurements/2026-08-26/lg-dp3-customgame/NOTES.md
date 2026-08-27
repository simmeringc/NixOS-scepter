# LG "HDR 4K" (DP-3) — 2026-08-26 evening, recalibrated for CUSTOM GAME

The monitor's picture mode was changed from **Custom (`0x0b`) to Custom Game (`0x0e`)** and
the whole calibration re-derived for it. Everything in `../lg-dp3/` is the Custom-mode
calibration and is now historical.

## Why the mode changed

The Mac's input on this monitor has been in **Custom Game the whole time**, which is why
"plug the Mac in and it looks perfect" was always a comparison against a panel state this
machine was not using. Since 2026-08-23 we had been calibrating **Custom**, chosen because
the panel accepted the correction better there — optimising for the maths rather than for the
thing being matched.

The user also reports Custom Game simply looks better, and identified part of it: **its
sharpness is 100 where Custom's is 50.** Note that **VCP `0x87` reads 50 in BOTH modes** — it
does not track the per-mode value, the same way `0x15` is undeclared but readable. The OSD was
the only way to see it. Sharpness is edge enhancement and a colorimeter reading a flat field
cannot detect it at all, so no measurement here would ever have found it.

## What the mode actually changes

Native panel, clamp off, same brightness, same session:

| | Custom Game (`0x0e`) | Custom (`0x0b`) |
|---|---|---|
| red | 0.6525, 0.3327 | 0.6523, 0.3326 |
| green | 0.3064, 0.6367 | 0.3062, 0.6363 |
| blue | 0.1487, 0.0582 | 0.1487, 0.0581 |
| gamut | 1.107× sRGB | 1.106× |
| **white** | **0.3059, 0.3085** | 0.3162, 0.3186 |
| white luminance | 97.4 cd/m² | 109.2 |
| black | 0.1379 | 0.1157 |

**The primaries are identical — the colour filters are the same.** What Custom Game changes is
the white balance (much cooler), the luminance (−11 %), and the black floor (+19 %). Plus the
sharpness, which is invisible to this instrument.

**And it is measurably harder to correct.** Channel crosstalk beside full green:

| | Custom Game | Custom |
|---|---|---|
| red arriving | **0.359** | 0.763 |
| blue arriving | **0.600** | 0.923 |
| yellow two-channel additivity | 0.974, d_xy 0.0072 | 0.990, d_xy 0.0029 |
| cyan two-channel additivity | 0.988, d_xy 0.0092 | 0.990, d_xy 0.0034 |

Only **36 %** of the red the matrix asks for beside full green actually arrives, against 76 %
in Custom. This is §23's original finding, and it is the price of the mode.

## What was derived

- **Response curve** from this panel's gray ramp: power fit 2.1034, knots strictly monotone,
  round trip exact to 2e-16. **One session only**, so the between-session spread that §19 used
  as a noise floor is not available — a second clamp-off ramp would halve the noise on the
  knots and is four minutes.
- **Matrix and white fold**: rows **0.913188 / 1.0 / 0.828124**. Blue moved a long way
  (0.9248 → 0.8281) because Custom Game's native white is much cooler and needs more blue
  taken out.
- **Crosstalk correction**, diagonal method as §25: green column
  0.013187 → **0.036734** on red and 0.037858 → **0.063116** on blue, paid for on each row's
  own diagonal so every row sum is held to the LSB.

Predicted, black-subtracted, with the correction in:

| | without the crosstalk fix | **with it** |
|---|---|---|
| green | 0.0183 | **0.0057** |
| red | 0.0009 | 0.0007 |
| blue | 0.0004 | 0.0004 |
| white | 0.0000 | 0.0000 |
| cyan | 0.0003 | 0.0027 |
| magenta | 0.0010 | 0.0003 |
| yellow | 0.0037 | 0.0073 |
| mean of all seven | 0.0035 | **0.0025** |

**Green improves 3.2×, and cyan and yellow are predicted to get worse** — the boost here is
2.8× rather than the 1.3× Custom needed, so it leaks further into colours that hold green at
full. Those two are scored without a crosstalk term; the measured secondary set says this mode
has strong crosstalk there too, so some of the boost will be eaten and the regression may not
materialise. **The measurement after the relogin is the arbiter.**

For honest comparison: the best Custom achieved was green **0.0026**. Custom Game's predicted
best is **0.0057**. **This mode is about half as correctable**, and that is the deliberate
trade for how it looks.

| File | Contents |
|---|---|
| `10-warmup.txt` | Settled 3.1 min, −0.06 %. |
| `00-srgb-patches.txt` | 43 patches, clamp ON, but with the *Custom* calibration — the mismatched state. |
| `61-clamp-off.txt` | 43 patches, clamp OFF — the native panel, what everything is derived from. |
| `50-crosstalk.txt` | Crosstalk, clamp OFF, at the derived codes 33/55. |
| `90-secondary.txt` | Secondary set, clamp OFF. |

## Outstanding

Built and verified in the binary (`6k777ly387aizn7yqqi7qfiz93ams18x`), **awaiting a switch and
a relogin**. After that, in order: verify the 43-patch, **re-fit the warm layer** (its
multipliers are Custom-mode and will be wrong here), and **re-derive the brightness ladder and
both presets** (Custom Game runs 11 % dimmer, so every cd/m² figure moves).
