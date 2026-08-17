# MacBook Pro — 2026-08-16

## Instrument

- **Meter:** Calibrite Display Pro HL (CCDIS3HL). Enumerates `0765:5020`,
  "X-Rite, Inc. / i1Display3". Argyll sees it as
  `X-Rite i1 DisplayPro, ColorMunki Display` on port 1.
- **Software:** ArgyllCMS 3.4.1 (nixpkgs, `my.hardware.argyllcms.enable`).
- **Command:** `spotread -e -x -y l -Y a <logfile>` — emissive absolute, Yxy,
  generic non-refresh display type, averaging mode.
- **Spectral correction: NONE.** This is the session's one real limitation.
  `-y` offered only the two generic i1D3 types; `-Y y` added nothing and nixpkgs
  argyllcms ships no `.ccss`/`.ccmx`. There is no mini-LED type available, so the
  meter is running on a factory calibration that does not match this panel's
  emission spectrum. Expect roughly ΔE 2–3 of *absolute* error, concentrated in
  white and in the fully saturated primaries. See §14.2b of the results doc.

## Display

- **Machine:** MacBook Pro, mini-LED (2021 or later).
- **Color profile:** Apple XDR Display (P3-1600 nits) — the default, deliberately.
  The question this session answers is what the Mac *looks like* in normal use,
  not what it can do in a reference mode.
- **Resolution:** default scaled. ProMotion on. Neither affects a solid patch.
- **Brightness:** **~45%** on the slider is the user's normal working level and is
  what every run here uses except `06`, which is **~75%**. Measured white at 45%
  is 69.8 cd/m². **The luminance is the authoritative record, not the slider
  position** — sliders are neither linear nor reproducible across machines and OS
  versions, so ~45% means nothing on its own and 69.8 cd/m² means everything.
- **Auto-brightness: OFF** for all runs, so the slider stayed where it was put.
  Night Shift: OFF throughout. True Tone varies by run, see the table below.
- Nothing installed on the Mac. Patches served over LAN from the NixOS host
  (`tools/patch-display.html`) and advanced by hand in Safari, fullscreen.

## Room

- Overhead light off, dark room, held constant for the whole session.
- Panel warmed up before the first reading.

## Files

All runs are the same 43-patch sRGB set in page order: white, R/G/B, C/M/Y,
black, gray ramp 0–100% in 10s, ColorChecker CC01–CC24.

| File | True Tone | Brightness | Room | Notes |
|---|---|---|---|---|
| `00-srgb-patches.txt` | off | ~45% | dark | **The reference.** Hand-driven, one Enter per patch. |
| `04-srgb-repeat.txt` | off | ~45% | dark | Same conditions, sensor re-seated. The noise-floor check. |
| `05-truetone.txt` | **on** | ~45% | **normal working light** | The lived condition. |
| `06-truetone-bright.txt` | **on** | **~75%** | normal working light | Brightness sweep. |
| `01-p3-patches.txt` | off | **~60%, see below** | dark | **The P3 set**, 9 patches, `patch-display-p3.html`. |

**`01` was taken at a higher brightness than intended.** It was meant to match
`00` at ~45%, and its white measured 143.2 cd/m² against `00`'s 69.8, so the
slider was left somewhere near 60%. **This costs nothing and no redo is needed**,
for two reasons established earlier in the session: brightness on this panel is
chromatically neutral (`05`→`06` moved luminance 328% and the white point
Δu'v' 0.0002), so every chromaticity in `01` is valid; and P3 white and sRGB
white are both simply display white, so `01`'s white luminance was never going to
carry information `00`'s did not. The P3 set's entire value is in the
chromaticities of its primaries and secondaries, and those are unaffected.
True Tone was confirmed off: `01`'s white sits Δu'v' 0.0005 from `00`'s.

`00` was taken one Enter at a time; `04` onward used `../../tools/measure-paced.py`,
which fires the meter itself and is why the later runs exist at all.

**Two deliberate departures from a controlled design, both worth understanding
before these are compared:**

**The room light differs between `00`/`04` and `05`/`06`.** True Tone adapts to
ambient, so measuring it in the dark would characterize a state that never occurs
in use. `05` and `06` were taken under the user's normal working light, making
them records of the *lived* condition rather than controlled ones. That is the
point of them, but it means `00` → `05` is not a single-variable comparison: room
light and True Tone changed together.

**`06` moves brightness while True Tone is still on**, so it could not by itself
separate "brightness changed the rendering" from "True Tone re-adapted".

**Resolved by the data: neither. Brightness on this panel is a pure luminance
control.** From `05` to `06` the white point moved Δu'v' 0.0002 and the CCT moved
4 K, both of which are the session noise floor, while luminance went up 328%.
Judged against each run's own white the mean ΔE00 is 0.16, also the noise floor,
and gamma held at 2.18–2.20. So the run that would have disambiguated (True Tone
off at ~75%) is not needed: brightness has no chromatic effect to disambiguate,
and True Tone did not re-adapt, because it tracks ambient light and the room did
not change.

**The luminance range this establishes:** ~45% slider = 69.8 cd/m² (True Tone off)
or 63.9 (on); ~75% slider = 273.2 cd/m². Roughly 4.3× for thirty slider points,
so the control is heavily perceptual rather than linear. Another reason the
slider position is not the record.

## Validity checks

- **Repeatability 0.09%.** Reading 1 (white) and reading 19 (gray 100%) are the
  same patch, `#FFFFFF`, taken 18 readings apart: 69.835 vs 69.769 cd/m². Drift
  and noise over the run are negligible and the averaging was sufficient.
- **Patch alignment verified.** All 43 readings map to the expected patch: the
  primaries land in the right Lab quadrants, black and gray 0% both read exactly
  zero, and the gray ramp is monotonic. No off-by-one.
- **Black read 0.0000 cd/m²** — at or below the meter's noise floor at this
  brightness. Contrast is therefore not measurable from this session. Expected,
  not a fault.

Analysis lives in `../../2026-07-05_srgb-clamp-results.md` §14.6, produced by
`../../tools/analyze.py`. This directory holds evidence, not conclusions.
