# LG "HDR 4K" (DP-3) — 2026-08-26 late, CUSTOM with sharpness 100

The test that decided which picture mode to keep. Same build
(`7vyaa1k8bqpf4zg0r3z5blc532pxyv0w`, the Custom calibration), same mode (`0x15` = `0x0b`),
same brightness (32), warm layer released — **the only variable against `../lg-dp3/` is the
monitor's sharpness setting, 50 → 100.**

## Why

The user's actual report was never about colour: **text is easier to read in Custom Game.**
Custom Game runs sharpness 100 where Custom runs 50. If sharpness is the whole of it, then
setting it in Custom keeps the mode that is twice as correctable *and* gets the text — but
two things had to be ruled out first, because both were reasoning rather than measurement:

1. Does sharpness cost colour accuracy? (Claimed twice that it cannot, because the patches
   are flat fields. That is an argument, not a reading.)
2. **Is sharpness what collapsed Custom Game's crosstalk to 0.36?** If so, sharpness 100 would
   wreck Custom too and the trade evaporates.

## Sharpness does not cost colour accuracy

| | sharpness 50 (`../lg-dp3/`) | **sharpness 100** |
|---|---|---|
| ColorChecker mean ΔE00 | 1.05 | **1.00** |
| max ΔE00 | 1.48 (CC14 green) | **1.39** (CC07 orange) |
| over 2.0 | 0 of 24 | 0 of 24 |
| white | 0.3103, 0.3261 | 0.3110, 0.3273 |
| Δu'v' from D65 | 0.0020 | **0.0013** |
| red / green / blue | 0.0026 / 0.0006 / 0.0006 | 0.0048 / 0.0016 / 0.0008 |
| cyan / magenta / yellow | 0.0041 / 0.0048 / 0.0013 | **0.0022** / **0.0032** / 0.0018 |
| contrast | 903:1 | 913:1 |

Some numbers better, some worse, none systematically — all inside the panel's own drift
(§31.2 measured 0.0019 in xy over seven hours). **Sharpness 100 is free on flat fields**, which
is what the argument predicted, now measured.

## And sharpness is NOT what collapsed Custom Game

Crosstalk, red arriving beside full green, all at the same codes 39/67 except Custom Game:

| | red | blue |
|---|---|---|
| Custom, sharpness 50 | 0.7627 | 0.9227 |
| **Custom, sharpness 100** | **0.7139** | **0.8856** |
| Custom Game (codes 33/55) | **0.3590** | 0.5998 |

Sharpness costs about **0.05** of the red. Custom Game costs **0.40**. So the crosstalk
collapse belongs to the mode's internal processing, not to the sharpness control, and the
crisp text can be had in Custom for almost nothing.

**Custom + sharpness 100 wins on every measured axis and ties on the one that prompted the
switch.** The Custom Game calibration derived earlier this evening (§33) is abandoned in
place; its constants remain in git at `e46b4dd` if the mode is ever revisited.

## What else the modes differ by, from the user's OSD

- **Black Stabilizer 60 in Custom Game, 50 in Custom.** This explains the black floor measured
  in §33 — 0.1379 against 0.1157 — as a deliberate shadow lift rather than anything the
  calibration caused. Adjustable in Custom too, if shadow detail turns out to be part of what
  looked better.
- **The colour settings are LOCKED OUT in Custom Game.** The user could not open them. So that
  mode ignores the colour preset and the RGB gains — while DDC reports 6500 K and 50/50/50 for
  *both* modes. That accounts for the white shift with no further theory.
- **Corrected:** it was written here that `0x87` "reads 50 in both modes" and does not track.
  It does track — it reads **80** once the user set 80 **in Custom**. What it reported while
  *Custom Game* was active and using 100 was 50. **A mode that locks a control also lies about
  it over DDC**; in Custom the reads are trustworthy.

## One optional refinement, not done

The shipped crosstalk correction was derived against ratio **0.7881**; with sharpness 100 the
ratio is **0.7139**, about 6 % lower. Green measured 0.0016 here against 0.0006 at sharpness
50, which is consistent with that. Re-deriving `derive-crosstalk-fix.py` against this run
would recover most of it — worth perhaps 0.0008 on green, and it costs a rebuild and a
relogin. Left undone deliberately: it is below the drift floor.

| File | Contents |
|---|---|
| `10-warmup.txt` | Settled 1.6 min, −0.12 %. |
| `00-srgb-patches.txt` | 43 patches, clamp ON, sharpness 100. |
| `50-crosstalk.txt` | Crosstalk, clamp OFF, codes 39/67, sharpness 100. |


## The sharpness control itself, measured (2026-08-26 late)

`70-sharpness-sharp50.txt`, `-sharp80.txt`, `-sharp100.txt`, from `probe-sharpness.py`.
The one spatial question this instrument can answer, and it needed the right patterns.

**Method.** A flat field has no edges, so no spatial processing can touch it — those are the
controls, and they held to 0.3 % across all three runs (white 41.95 / 41.97 / 42.07), so the
runs are comparable. An edge pattern's physically correct reading is the **linear mean of its
two levels**, because Y is linear: a black/white pattern must read 21.02 here and a 64/191
pattern 12.17. Patterns are drawn on a canvas sized by `devicePixelRatio` so a "1px" stripe is
one DEVICE pixel — at scale 1.5 a CSS pixel would have been resampled by the browser first,
measuring its filter instead of the panel's.

**Result — the control is pure overshoot, and 50 is exact:**

| pattern | 50 | 80 | 100 |
|---|---|---|---|
| checker 1px 0/255 | −2.7 % | +27.8 % | +49.5 % |
| stripes 1px 0/255 | −0.1 % | +30.4 % | +52.2 % |
| **stripes 2px 0/255** | **0.0 %** | **+43.7 %** | **+76.6 %** |
| stripes 4px 0/255 | 0.0 % | +24.8 % | +40.4 % |
| stripes 1px 64/191 | +0.3 % | +19.4 % | +36.2 % |
| stripes 4px 64/191 | −0.1 % | +13.7 % | +26.7 % |

**Sharpness 50 is mathematically exact passthrough** — every edge pattern within 0.3 % of the
linear mean. **100 manufactures 27–77 % of light that is not in the signal.** The response is
roughly linear in the setting; 80 keeps 57 % of what 100 adds. The OSD moves in steps of 10
even though DDC reports a 0–100 range.

**The 2px pattern is always worst hit**, which puts the sharpening kernel at about two pixels
— the stroke width of text at this resolution, and why the effect on text is so much stronger
than on anything else.

**A hypothesis this refuted.** It was reasoned here that a game mode exists to *remove*
processing, so 100 might be passthrough and 50 might be a smoothing filter. Measurement says
the opposite: 50 is clean, 100 is heavy enhancement. Plausible mechanism, wrong direction.

**No effect on the colour work.** Every flat patch is unchanged, so the calibration stands
whatever the setting. This is a rendering preference sitting on top of a correct pipeline.
Settled at **80** by the user, knowingly.
