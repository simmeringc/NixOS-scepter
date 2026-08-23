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
| `lg-27up850n-w-i1-pro-2.ccss` | The exact correction applied. |

Score them with `tools/analyze-shadow.py <srgb-arm> <measured-arm>` (it
black-subtracts, which §19.6 explains is not optional) and `tools/analyze.py` for
the 43-patch file.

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
