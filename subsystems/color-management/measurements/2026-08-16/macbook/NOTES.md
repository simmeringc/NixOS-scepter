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
- **Brightness:** the user's normal working level, reported as slightly under 50%
  on the slider. Measured white came out at 69.8 cd/m². **The luminance is the
  authoritative record here, not the slider position** — sliders are not
  reproducible across machines or OS versions.
- **True Tone: OFF.** Auto-brightness: OFF. Night Shift: OFF.
- Nothing installed on the Mac. Patches served over LAN from the NixOS host
  (`tools/patch-display.html`) and advanced by hand in Safari, fullscreen.

## Room

- Overhead light off, dark room, held constant for the whole session.
- Panel warmed up before the first reading.

## Files

All runs are the same 43-patch sRGB set in page order: white, R/G/B, C/M/Y,
black, gray ramp 0–100% in 10s, ColorChecker CC01–CC24.

| File | Conditions |
|---|---|
| `00-srgb-patches.txt` | **The reference.** True Tone off, working brightness, dark room. Hand-driven. |
| `04-srgb-repeat.txt` | Same conditions, sensor re-seated, driven by `measure-paced.py`. The noise-floor check. |
| `05-truetone.txt` | **True Tone ON**, normal working room lighting, same brightness. |

`00` was taken one Enter at a time; `04` onward used `../../tools/measure-paced.py`,
which fires the meter itself and is why the later runs exist at all.

**The room light differs between `00`/`04` and `05`, deliberately.** True Tone
adapts to ambient, so measuring it in the dark would describe a condition that
never happens in use. `05` was taken under the user's normal working light. That
makes `05` a record of the *lived* condition rather than a controlled one, which
is the point of it.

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
