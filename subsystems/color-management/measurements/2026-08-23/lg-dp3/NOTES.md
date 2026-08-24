# LG "HDR 4K" (DP-3) — 2026-08-23, the two-arm shadow session

The session the measured-response LUTs were built for (results doc §19, commit
`ea24f09`). First measurement of those LUTs on glass: they went live at the
2026-08-23 14:09 reboot, verified by `applying mode Clamp, response Measured` in
this boot's journal and by the running binary carrying `srgb-clamp-response`.

Both transfer curves measured in **one sitting on one panel state**, switched only
by `~/.config/niri/srgb-clamp-response`, which is the comparison §18.3 could not
make. Analysis goes into the results doc as §21; this file is the conditions.

## Instrument

- **Meter:** Calibrite Display Pro HL (CCDIS3HL), `0765:5020`, an i1d3.
- **Software:** ArgyllCMS 3.4.1.
- **Spectral correction: `lg-27up850n-w-i1-pro-2.ccss`** (copied into this
  directory), the same file as 2026-08-20 so the two sessions are comparable.
  `DISPLAY_TYPE_REFRESH YES`, so the instrument ran in refresh mode.
- **Command:** `run-lg-session.py --sets shadow|srgb --ccss ...` →
  `spotread -e -x -X <ccss> -Y a`.

## Display and machine

- Same LG, serial `0x0006359D`, DP-3, 3840×2160, scale 1.5. RTX 5080, NVIDIA 595
  open modules.
- **sRGB clamp ON**, §16.4 matrix with the §17.8 white fold, mode file `clamp`.
  niri `y71qjs4vf806mw48590fpfsbsvhw74g2` — the LUT-carrying build, running (not
  merely built; the reboot is what made it live).
- **Brightness 32/100** for every reading except `31-lived-shadow-b21.txt`, which
  is at 21/100. 32 was chosen to match every prior patch session, so the response
  knots and this measurement of them share a backlight level. Contrast 70, preset
  6500 K, gains 50/50/50, all read-only — **no colour DDC writes this session**
  (§17.6: they fail and corrupt the panel until a modeset).
- **Night light off** (Noctalia `nightLight.enabled=false`; it was already off,
  the warm engine having moved to `gamma-hold` on 2026-08-21).
- **Warm layer released for the clean arms.** `device-manager warmth-engine off`,
  confirmed `gamma-hold` inactive, before `00-` and `20-`. Re-enabled at
  R 1.0000 / G 0.7013 / B 0.4337 for `30-` and `31-`, and left enabled afterwards.
  **`run-lg-session.py` does not know about this** — it turns off Noctalia's night
  light, which is no longer the engine holding the ramps, so a warm layer left
  running would have characterised `gamma-hold` instead of the panel. Done by hand
  here; see the results doc §21 for the fix.
- Arms switched by writing `~/.config/niri/srgb-clamp-response` then
  `niri msg output DP-3 off/on` — a full modeset, which is what re-arms scanout
  (§11.4) and makes both 1-D stages re-read the file. Each switch verified in the
  journal before the meter ran, never assumed.
- Browser: Chrome app mode, throwaway profile, `--force-color-profile=srgb`,
  fullscreen on DP-3.
- Room: unchanged for the whole session. Panel lit well over 30 minutes before the
  first reading, and 12 minutes at 32/100 before it.

## Files

| File | Contents |
|---|---|
| `20-shadow-srgb.txt` | Shadow set, clean, `response=srgb` — the curve that shipped before. |
| `20-shadow-measured.txt` | Shadow set, clean, `response=measured` — the fix. |
| `00-srgb-patches.txt` | 43 readings, sRGB set, clean, `measured`. For the record. |
| `30-warm-shadow-srgb.txt` | Shadow set with the warm layer on, `srgb` curve. |
| `30-warm-shadow-measured.txt` | Same, `measured` curve — the §19.5 white check. |
| `31-lived-shadow-b21.txt` | The lived state end to end: warm layer, brightness 21. |
| `40-clamp-off-primaries.txt` | 43 readings, **clamp off** (mode file, no rebuild) — the native panel through the corrected meter. |
| `50-crosstalk.txt` | The crosstalk set, clamp off: each dim channel alone and beside full green. |
| `60-crosstalk-after-osd.txt` | Crosstalk set again, after Picture Mode was set to **Custom**. |
| `61-clamp-off-after-osd.txt` | 43 readings, clamp off, in Custom mode — the inputs the new matrix is derived from. |
| `lg-27up850n-w-i1-pro-2.ccss` | The exact correction applied. |

Score them with `tools/analyze-shadow.py <srgb-arm> <measured-arm>` (it
black-subtracts, which §19.6 explains is not optional), `tools/analyze.py` for the
43-patch files, `tools/analyze-native.py 40-… 00-…` for the panel-vs-rendered
comparison, and `tools/analyze-crosstalk.py 50-… 00-…` for the one that found the
cause of the green residual.

The `40-` and `50-` runs were taken **after** the others, with the clamp switched off
at runtime (`echo off > ~/.config/niri/srgb-clamp-mode` plus a DP-3 modeset) and put
back afterwards. The panel had drifted 3 % by then — white 98.7 cd/m² black-subtracted
against the clamp-on run's 95.6 at the same OSD 32, of which the §17.8 row scaling is
most and drift the rest — so compare their chromaticities freely and their absolute
luminances with care.

## Whites, black-subtracted

| arm | Y cd/m² | x | y | black cd/m² | white repeat |
|---|---|---|---|---|---|
| clean b32, `srgb` | 95.43 | 0.3166 | 0.3331 | 0.1375 | 0.13 % |
| clean b32, `measured` | 95.55 | 0.3168 | 0.3335 | 0.1368 | 0.07 % |
| warm b32, `srgb` | 52.58 | 0.4557 | 0.4111 | 0.1372 | 0.00 % |
| warm b32, `measured` | 52.58 | 0.4558 | 0.4112 | 0.1378 | 0.00 % |
| **lived b21, `measured`** | **40.44** | **0.4556** | **0.4112** | 0.1058 | 0.00 % |

## Headline findings

- **The shadow fix works, black-subtracted and clean:** the `measured` arm holds
  Δu'v' 0.0007–0.0023 from white across codes 12–56, where the `srgb` arm reaches
  0.0120 at code 12 and 0.0113 at code 16. 10 of 11 steps improved, none worse.
- **The 43-patch run shows nothing, as predicted:** mean ΔE00 1.12, max 1.77
  (CC04 foliage), 0 of 24 over 2.0, against 2026-08-20's 1.13 / 1.89 / 0. Green
  primary d_xy 0.0148 against 0.0152 — the "barely" §19.6 promised.
- **§19.5 holds:** warm white moved d_xy 0.0001 between the two curves (predicted
  0.0002) and luminance 0.0002 % (predicted −0.06 %). No re-fit needed.
- **The lived white still matches the Mac:** (0.4556, 0.4112) against the Mac's
  lived (0.4557, 0.4108). Three days and a transfer-curve change later.
- **New, and not caused by this change: the warm layer's tint is
  level-dependent.** Both warm arms sit 0.0086 off the warm white at code 64 and
  drift further down the ramp, identically in both arms. `gamma-hold` multiplies
  the *encoded* signal, which is only level-independent for a pure power curve.
- **White is 95.6 cd/m² at 32/100 against 100.9 on 2026-08-20**, same settings, a
  5 % drop over three days. Lived luminance is 40.4 against the 41.7 the mode
  coupling was set for — 3 % low, not worth a change, but the brightness ladder is
  no longer exactly what §18 measured.

Readings below **code 20 in the warm arms are leak-dominated** and carry little
information: the signal there is under twice the panel's 0.1058–0.1378 cd/m² black
floor. The clean arms are honest to code 12, and the deepest step (code 8) is at
the floor in every arm.

## Second half of the session: why green is still off

Prompted by the user reporting the greens still looked wrong after all of the above.
They were right, and it is not the pipeline. Full analysis in results doc §22.

- **The shipped matrix was aimed with an uncorrected meter.** Native primaries through
  the correction: R (0.6524, 0.3326), G (0.3062, 0.6371), B (0.1489, 0.0581), against
  the 2026-08-16 values the §16.4 matrix was derived from — R off by **0.0088**, G by
  0.0036, B by 0.0011. Most of the meter error is in red, not green.
- **The panel is additive at full drive:** white against R+G+B is d_xy **0.0009**,
  luminance 1.006. A 3×3 is not architecturally ruled out.
- **The pipeline hits its own targets everywhere except green.** Predicted from the
  true panel and the known CTM: red 0.0007, blue 0.0004, white 0.0015 — green
  **0.0092**, too saturated. Only 68 % and 69 % of the red and blue the matrix adds to
  desaturate green actually arrives.
- **Because a dim channel is worth about half as much beside a bright one.** R at code
  47 contributes Y 0.5923 alone and 0.2892 beside full green (**0.49**); B at code 53,
  0.2925 alone and 0.1178 beside it (**0.40**).
- **And it is the panel, not us:** handing the panel the clamp's own output codes with
  the clamp **off** measures (0.3050, 0.6158) against the clamp-on green's
  (0.3051, 0.6155) — **d_xy 0.0003**. Two different paths, the same photons.
- **The shipped green row's diagonal is +1.005887**, over unity, so full-scale green
  clips and the red subtraction the matrix wants there clips with it.

OSD state during all of this, read-only over DDC, never written: brightness 32 (21 for
`31-`), contrast 70, colour preset `0x14` = 6500 K, gains 50/50/50, VCP `0x15` = `0x0e`.
The panel's capability list offers `0x15` values 01 06 09 10 11 13 14 28 29 32 44 48 and
a block of manufacturer-specific features (`0xE4`–`0xE9`, `0xF4`–`0xF9`) whose meanings
are not published. **Nothing here was written** — §17.6 stands: colour writes fail on
this panel and corrupt its state until a modeset.


## Third part of the session: Picture Mode

The monitor was switched from its previous picture mode (VCP `0x15` = `0x0e`) to
**Custom** (`0x0b`); nothing else on the monitor was touched, and the R/G/B gains were
confirmed still at 50/50/50 with the preset still 6500 K. Everything from `60-` on is in
Custom mode, everything before it is not, and the two are not comparable as a panel.

`60-` and `61-` were taken at brightness 32 to match the earlier runs; the monitor was
left at 50 afterwards, which is where the operator had put it.

What changed, and what was re-derived from it, is results doc §23. Short version: the
panel was discarding half the clamp's correction and now discards about 16 % of it evenly,
contrast went 732:1 → 973:1, and the matrix, white fold and response curve were all
rebuilt because every one of their inputs had moved.