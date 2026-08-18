# LG "HDR 4K" (DP-3) — 2026-08-18, sRGB clamp ON

First measurement of the panel behind the §16.4 measured-primary clamp. The
2026-08-16 session is the clamp-off baseline; same meter, same room, same
`-y l` with no spectral correction, so the two sessions compare cleanly.

## Instrument

- **Meter:** Calibrite Display Pro HL (CCDIS3HL), `0765:5020`, an i1d3.
- **Software:** ArgyllCMS 3.4.1.
- **Command:** `spotread -e -x -y l -Y a <logfile>`, driven by
  `../../tools/run-lg-session.py`.
- **Spectral correction: NONE** (`-y l`, generic non-refresh). Same ~ΔE 2–3
  absolute error as the baseline, concentrated in white and saturated
  primaries; it cancels in the 08-16 vs 08-18 comparison.

## Display and machine

- Same LG, serial `0x0006359D`, DP-3, 3840×2160 @ 59.997, scale 1.5.
  RTX 5080, NVIDIA 595.80 open modules. NVIDIA-primary render since
  2026-08-18 (was iGPU-primary on 08-16) — white and primaries in the clean
  state match the 08-16 session, so the render-device change did not move the
  signal path.
- **sRGB clamp ON**, §16.4 measured-primary matrix, verified three ways this
  session: `srgb-clamp: applying mode Clamp` + `CTM set` in the journal, the
  §16.4 constants read back from the live CTM blob on the DP-3 CRTC
  (card2, CRTC 62), and a `ctm-swap` probe that visibly swapped channels at
  scanout.
- **Night light OFF for the duration**, restored after.
- **Brightness 32/100 (OSD via DDC), contrast 70, preset 6500 K, gains
  50/50/50, picture mode VCP 0x15 = 0x0e.** Measured white 101.9 cd/m².
- **Browser:** Chrome app mode, throwaway profile, fullscreen on DP-3.
- Room dark, panel warm (running all evening).

## Files

| File | Contents |
|---|---|
| `00-srgb-patches.txt` | 43 readings, sRGB set, **clean panel state** (white 101.9 cd/m², 7253 K). The measurement of record. |
| `10-srgb-patches-ddc-artifact-state.txt` | The same 43 patches measured, unknowingly, in the DDC-write artifact state (white 112.7 cd/m², 6486 K). Kept as the only full characterization of that state. |

## The DDC-write artifact state (why there are two runs)

Writing any color VCP this panel refuses (`0x14` preset, `0x16/18/1a` gains,
`0x15` picture mode) fails `DDCRC_VERIFY`, commits nothing — and knocks the
panel into a transient state that is **+9 % luminance (103→112.7 cd/m²) and
~800 K warmer (7253→6486 K)**, invisible to read-back (every VCP reports its
nominal value) and cleared only by a full modeset. Brightness (`0x10`) writes
commit normally and do not trigger it.

The first 43-patch run of the evening happened after a failed picture-mode
write sweep with no intervening modeset, so it measured that state end to end.
The `00-` run is the redo after `niri-srgb-scanout-revive` forced a modeset;
its white matches both the 08-16 baseline and the same-evening spot checks, so
the clean state is the panel's real state.

Curiously the artifact state sits nearly on D65 (Δu'v' 0.0046) — closer than
the panel's own 6500 K preset gets. It is still unusable: volatile,
unreported, and only reachable by a firmware misstep.

## Validity checks

- **Repeatability 0.00 %** (white vs gray 100 %, 18 readings apart).
- Clean-state white 101.9 cd/m² / 7253 K against the baseline's 103.2 / 7237 K
  (the small luminance gap is backlight drift; chromaticity agrees to 0.0004).
- Clamp-off spot reads this evening reproduced the 08-16 native green primary
  to 0.0002 in x before the session ran.

Analysis and conclusions are in `../../2026-07-05_srgb-clamp-results.md` §16.7.
