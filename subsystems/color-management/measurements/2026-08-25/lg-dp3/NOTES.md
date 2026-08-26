# LG "HDR 4K" (DP-3) — 2026-08-25, the re-derived clamp on glass

The first measurement of the matrix, white fold and response curve that were all
re-derived on 2026-08-23 after the monitor was moved to **Custom** picture mode
(results doc §23). They were built and committed that day but could not be
measured: a niri patch only goes live at login, and the relogin happened today.

This session is a **verification**, not a characterisation. The claim under test
was written down before any reading was taken, which is what the prediction
section below is for.

## Instrument

- **Meter:** Calibrite Display Pro HL (CCDIS3HL), `0765:5020`, an i1d3.
- **Software:** ArgyllCMS 3.4.1.
- **Spectral correction: `lg-27up850n-w-i1-pro-2.ccss`** (copied into this
  directory), byte-identical to the copy in `2026-08-23/lg-dp3/`
  (`sha256 2fa289d4…`), so the two sessions are directly comparable.
  `DISPLAY_TYPE_REFRESH YES`, so the instrument ran in refresh mode.
- **Command:** `run-lg-session.py --expect-clamp on --sets srgb,shadow --ccss …`
  → `spotread -e -x -X <ccss> -Y a`.

## Display and machine

- Same LG, serial `0x0006359D`, DP-3, 3840×2160, scale 1.5. RTX 5080, NVIDIA 595
  open modules.
- **sRGB clamp ON, and it is the re-derived one.** niri
  `bv66f7f8i1vrg2yw0km3rmvqaxvywpml`. Confirmed by finding the nine `GAMUT` words
  in the running binary rather than trusting the store path, and by
  `applying mode Clamp, response Measured` in this boot's journal. Matrix rows sum
  0.881129 / 1.0 / 0.924822.
- **Response curve `measured`**, by absence: `~/.config/niri/srgb-clamp-response`
  does not exist, which the patch reads as Measured.
- **Picture Mode Custom** (VCP `0x15` = `0x0b`), unchanged since 2026-08-23.
  **Brightness 32/100** to match every prior patch session, contrast 70, preset
  `0x14` = 6500 K, gains 50/50/50. All read-only — **no colour DDC writes**
  (§17.6: they fail on this panel and corrupt its state until a modeset).
  Brightness was at 50 when the session began and was set to 32 over DDC, which
  restarts the panel's thermal clock; see warm-up.
- **Night light off**, and the **warm layer released** (`device-manager
  warmth-engine off`, `engine` polled until it read `off`) before the panel was
  left to warm, so it warmed at the light level it was measured at.
- **Browser: Brave**, not Chrome. Chrome was uninstalled earlier the same day
  (`a386d41 feat(browsers): drop InfiniteTabsFreezing and uninstall chrome`) and
  every prior session in this subsystem used it. Brave is the same Chromium 151
  build, run the same way — `--app`, throwaway profile,
  `--force-color-profile=srgb`, fullscreen on DP-3 — so the measurement path is
  unchanged, but the swap is recorded here because it is the one condition that
  differs from 2026-08-23 for reasons unrelated to colour.
- Room: unchanged for the whole session.

## Warm-up, measured rather than assumed

Every previous set of notes asserts a fixed wait ("well over 30 minutes",
"12 minutes at 32/100"). This session used `warmup-watch.py`, which holds white
and reads on an interval until the drift settles, and wrote the curve to
`10-warmup.txt`. The panel had ~40 minutes at brightness 32 before the watch
started, and `DP-3 dpms=On` throughout — the session locked itself on idle during
the setup, but a lock screen does not cut the backlight, so the warm-up survived
it.

## The prediction, written before the readings

From `predict-clamp.py`, using the clamp-off panel measured in Custom mode
(`2026-08-23/lg-dp3/61-clamp-off-after-osd.txt`) and the shipped matrix:

| | target | predicted | d_xy | model |
|---|---|---|---|---|
| R | 0.6400, 0.3300 | 0.6391, 0.3301 | 0.0009 | ideal |
| G | 0.3000, 0.6000 | 0.3004, 0.6031 | 0.0031 | ideal |
| G | 0.3000, 0.6000 | 0.3007, 0.6063 | 0.0063 | + measured crosstalk |
| B | 0.1500, 0.0600 | 0.1500, 0.0601 | 0.0001 | ideal |
| W | 0.3127, 0.3290 | 0.3127, 0.3290 | 0.0000 | ideal |

Green is quoted twice because a 3×3 cannot express "a dim channel is worth less
beside a bright one", so the crosstalk row is the error the matrix structurally
cannot reach. Which of the two green figures the panel lands on decides the next
move: the ideal one means the matrix is finished, the crosstalk one means the
correction has to move into the drive levels instead.

The crosstalk ratios (R ×0.8347, B ×0.9045 beside full green) were measured at
codes 47 and 53, chosen for the matrix that shipped *before* the re-derivation.
The new green row asks red for linear 0.0123 against the 0.0270 those ratios were
measured at, so 0.0063 is a bound rather than a precise figure.

For scale: the same green measured **0.0148** from target on 2026-08-23, before
any of this was rebuilt.

## Files

| File | Contents |
|---|---|
| `10-warmup.txt` | White held at brightness 32, read every 60 s until the drift settled. |
| `00-srgb-patches.txt` | 43 readings, sRGB set, clamp ON, `measured` curve. The verification. |
| `20-shadow-measured.txt` | Shadow set, clamp ON, `measured` curve. |
| `lg-27up850n-w-i1-pro-2.ccss` | The exact correction applied. |

Score them with `tools/analyze.py` for the 43-patch file and
`tools/analyze-shadow.py` for the shadow arm (it black-subtracts, which §19.6
explains is not optional).

## Results

**The prediction held, and the green one that held was the crosstalk figure.**

Black-subtracted, which is the basis the predictions were computed on. `analyze.py`
prints the primaries without the subtraction, so its numbers differ slightly and the
table below is the one to compare against a prediction:

| | 2026-08-23 | d_xy | 2026-08-25 | d_xy | predicted | d_xy |
|---|---|---|---|---|---|---|
| R | 0.6418, 0.3266 | 0.0038 | **0.6404, 0.3303** | **0.0005** | 0.6391, 0.3301 | 0.0009 |
| G | 0.3051, 0.6155 | 0.0163 | **0.3007, 0.6060** | **0.0061** | 0.3004, 0.6031 | 0.0031 |
| B | 0.1497, 0.0594 | 0.0006 | **0.1499, 0.0601** | **0.0002** | 0.1500, 0.0601 | 0.0001 |
| W | 0.3168, 0.3333 | 0.0059 | **0.3113, 0.3277** | **0.0020** | 0.3127, 0.3290 | 0.0000 |

- **Green improved 2.7x**, 0.0163 to 0.0061.
- **Green landed 0.0003 from the crosstalk prediction** (0.3007, 0.6063) and 0.0030
  from the linear-panel one — 92 % of the way from ideal to the crosstalk bound.
  That is the question §23 left open, answered: the matrix is doing its job, and
  what is left in green is the panel's channel crosstalk. **The clamp has to ask
  for more red and blue beside full green than linear algebra says.** (Written
  here first as "which a 3x3 cannot express, so the correction has to move into
  the drive levels" — see the second part of this session below, and results doc
  §24.3.1: a matrix cannot *model* the crosstalk, but it can *carry* the
  compensation, and the one built later the same evening does.)
- **Red and blue are effectively exact**, 0.0005 and 0.0002, both better than
  predicted.
- **White is 0.0020 off D65** where the fold was solved to land on it exactly
  (Δu'v' 0.0011, well inside a JND). The fold was solved against the panel as
  measured on 2026-08-23; two days of drift and the meter's own repeatability
  cover this without needing another explanation.

Everything else, from `analyze.py`:

| | 2026-08-23 | 2026-08-25 |
|---|---|---|
| ColorChecker mean ΔE00 | 1.12 | **1.01** |
| ColorChecker max ΔE00 | 1.77 (CC04 foliage) | **1.42** (CC14 green) |
| over ΔE 2.0 | 0 of 24 | 0 of 24 |
| secondary cyan / magenta / yellow d_xy | 0.0067 / 0.0024 / 0.0091 | **0.0024** / 0.0034 / **0.0032** |
| contrast | 699:1 | **930:1** |
| white at brightness 32 | 95.6 cd/m² | 105.5 cd/m² |
| shadow set, worst Δu'v' | 0.0071 (code 8) | **0.0033** (code 8) |
| shadow set, mean Δu'v' | 0.0023 | **0.0019** |
| white repeatability across the run | 0.07 % | 0.03 % |

Magenta is the one number that moved the wrong way, 0.0024 to 0.0034, and it is
small enough to be the run-to-run difference rather than a regression.

Gray ramp gamma tracks 2.05–2.22 across codes 26–230, and neutral drift is
≤0.0010 Δu'v' from code 51 upward. The luminance and contrast jumps are the
picture-mode change, not this build: 2026-08-23's 43-patch run was taken before
the monitor was moved to Custom.

## The meter returns identical readings for an unchanging stimulus

Worth writing down because it looks exactly like a stuck instrument. The four
warm-up readings were byte-identical in spotread's own log — XYZ to six decimals,
four times, 60 s apart. Real photometric noise would show in the third digit.

It is not stuck. The capture's first seven patches were seven distinct values, and
the first white of the capture differed from the warm-up's white by 0.06 %. What
this appears to be is determinism: an i1d3 in refresh mode, integrating over a
fixed number of refresh periods against a static field, returns the same counts
and therefore the same XYZ.

The consequence for `warmup-watch.py` is benign — identical readings mean the
light did not move by more than the meter's quantisation, which is the answer the
check exists to get. The consequence for anything that reads *repeatability* off
repeated identical patches is not: a repeat taken back-to-back will read 0.00 %
and mean nothing. The 0.03 % figure above is honest because those two white
readings sit 18 patches apart.

## Open after this session

- **The crosstalk correction.** Confirmed as the dominant remaining error, in
  green specifically. No 3x3 reaches it.
- **The warm layer has not been re-fitted.** Restored to gamma-hold at
  R 1.0000 / G 0.7013 / B 0.4337, the multipliers fitted to the *old* picture
  mode and the *old* matrix. Not measured this session.
- **The brightness ladder still predates Custom mode.** White at brightness 32 is
  105.5 cd/m² against the 95.6 the ladder was built on, so every cd/m² figure in
  §18 is now low by about 10 %.

## Second part of the session: crosstalk at the levels the clamp actually uses

`50-crosstalk.txt`, taken **clamp off** (mode file, no rebuild) after the runs above, with
the warm layer released and restored by the runner. Analysis is results doc §25.

**Driven at codes 35 and 65, not the set's frozen 47 and 53.** Those were chosen for the
matrix that shipped before the re-derivation, and the new green row asks red for less than
half that level, so the old codes measured the ratio somewhere the clamp never operates.
They are derived from the shipped matrix and response curve now — score this file with
`--codes 35,65`, because the matrix has since moved again and the derived codes with it.

- **R x0.7881, B x0.9103** beside full green, against 0.8347 / 0.9045 at the old codes.
  Red's crosstalk is worse at the lower drive the clamp now uses.
- **The pipeline is exonerated exactly, for the second matrix running:** handing the panel
  the clamp's own output codes with the clamp off measures green **0.3007, 0.6060** — the
  same four decimals as the clamp-on green measured an hour earlier.
- **Headroom:** the three channels summed alone give **0.3000, 0.6015**, d_xy 0.0015 from
  sRGB green, against the 0.0061 rendered. The whole gap is crosstalk.

A corrected matrix is built from this (results doc §25.3), boosting the green column and
paying for it on each row's diagonal so every row sum is held to the LSB. Predicted green
**0.0061 → 0.0031**. Not measured — it needs a rebuild and a relogin.

| File | Contents |
|---|---|
| `50-crosstalk.txt` | Crosstalk set, clamp OFF, driven at codes 35/65. |

## Third part of the session: the crosstalk-corrected matrix, measured

After the relogin that made results doc §25 live. Running niri
**`7vyaa1k8bqpf4zg0r3z5blc532pxyv0w`**, confirmed by finding the corrected `GAMUT` words in
the running binary and by `applying mode Clamp, response Measured` in the new boot's
journal. Same meter, same `.ccss`, same Custom mode, brightness 32, warm layer released,
night light off.

Warm-up (`60-warmup.txt`) settled in **4.6 min at −0.06 % from cold** — the monitor stayed
powered through the relogin, so only the GPU side restarted and the backlight never cooled.
Unlike the first warm-up of the evening the readings varied step to step (−0.027, +0.001,
−0.031 %), which is one more sign the earlier byte-identical run was a stable panel and not
a stuck meter.

### It did what §25 predicted

Black-subtracted, the basis the predictions were stated on:

| | §24 matrix | d_xy | §25 matrix | d_xy | predicted |
|---|---|---|---|---|---|
| R | 0.6404, 0.3303 | 0.0005 | 0.6403, 0.3302 | **0.0004** | 0.0010 |
| G | 0.3007, 0.6060 | 0.0061 | 0.3006, 0.6026 | **0.0026** | 0.0031 |
| B | 0.1499, 0.0601 | 0.0002 | 0.1498, 0.0601 | **0.0002** | 0.0002 |
| W | 0.3113, 0.3277 | 0.0020 | 0.3111, 0.3275 | **0.0022** | unchanged |

- **Green 0.0061 → 0.0026, a little better than the predicted 0.0031.**
- **White moved 0.0002 between the two matrices**, which is the meter's own resolution. The
  row sums were forced to the shipped integers, so this was a guarantee rather than a
  prediction, and it held.
- **Red did not pay the predicted 0.0010** — it came out 0.0004, marginally better than
  before. The prediction was pessimistic there.

Unsubtracted, from `analyze.py`, which is where the secondaries live:

| | §24 matrix | §25 matrix |
|---|---|---|
| red | 0.0020 | 0.0022 |
| green | 0.0048 | **0.0014** |
| blue | 0.0008 | 0.0008 |
| cyan | 0.0024 | 0.0024 |
| magenta | 0.0034 | 0.0033 |
| **yellow** | 0.0032 | **0.0015** |
| ColorChecker mean ΔE00 | 1.01 | **0.98** |
| ColorChecker max ΔE00 | 1.42 (CC14 green) | **1.33** (CC10 purple) |
| shadow worst Δu'v' | 0.0033 | 0.0036 |
| contrast | 930:1 | 917:1 |

**Yellow was the open question in §25.4 and it resolved the optimistic way**, 0.0032 →
0.0015. Yellow holds green at full and therefore takes the green-column boost in full, and
its own crosstalk was never measured; the two bounding assumptions were "improves to
~0.0002" and "stays about where it is". It improved. Cyan is unchanged, which is inside the
noise at that size either way.

**The ColorChecker maximum moved off green.** The worst patch was CC14 green; it is now
CC10 purple. Green is no longer the largest error anywhere in the set.

The shadow ramp and contrast did not move, which is the row-sum guarantee showing up a
second way: the correction moves light between each row's diagonal and its green entry
without changing the row's total, and a gray ramp only sees the total.

| File | Contents |
|---|---|
| `60-warmup.txt` | White held after the relogin, settled in 4.6 min. |
| `70-srgb-patches.txt` | 43 readings, clamp ON, **crosstalk-corrected matrix**. |
| `71-shadow-measured.txt` | Shadow set, same. |
