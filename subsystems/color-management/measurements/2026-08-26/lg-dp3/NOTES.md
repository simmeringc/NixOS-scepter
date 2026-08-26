# LG "HDR 4K" (DP-3) — 2026-08-26, the full re-characterisation

Run unattended overnight after the `nixos-rebuild switch` that made the re-fitted warm-layer
multipliers and the new brightness presets the defaults. Everything in the subsystem
re-measured in one sitting on one panel state, to answer a user report that the colours
still did not look like the Mac's.

## Conditions

Same meter (Calibrite Display Pro HL, `0765:5020`), same `lg-27up850n-w-i1-pro-2.ccss`,
ArgyllCMS 3.4.1. niri `7vyaa1k8bqpf4zg0r3z5blc532pxyv0w` — the crosstalk-corrected matrix,
`applying mode Clamp, response Measured`. Custom picture mode, contrast 70, preset 6500 K,
gains 50/50/50, all read-only. Night light off, warm layer released for every reading here.
Brightness 32 for signal-to-noise; chromaticity is brightness-invariant on this panel
(transmission flat to 1 part in 5000 across OSD 16/17/19/21), and the panel was restored to
the lived preset 19 afterwards.

| File | Contents |
|---|---|
| `10-warmup.txt` | Settled in 2.1 min, −0.03 %. |
| `00-srgb-patches.txt` | 43 patches, clamp ON, sRGB-tagged. |
| `20-shadow-measured.txt` | Shadow ramp, clamp ON. |
| `01-p3-patches.txt` | 9 patches, clamp ON, **P3-tagged**. |
| `50-crosstalk.txt` | Crosstalk, clamp OFF, at the derived codes 39/67. |
| `90-secondary.txt` | Secondary set, clamp OFF. |
| `61-clamp-off.txt` | 43 patches, clamp OFF — the native panel today. |

## The headline, and it is not what the calibration numbers say

**For sRGB content this display is now essentially exact.** Black-subtracted, clamp on:
R **0.0003**, G **0.0018**, B **0.0002** from the sRGB primaries, and the rendered gamut area
is **1.003× sRGB**. The MacBook's own screen renders sRGB at 1.03×, so on sRGB content this
panel is now *more* accurate than the reference it was chasing.

**For P3-tagged content it renders 1.004× — identical to its sRGB rendering.** The MacBook
renders the same P3 page at **1.35× sRGB**. That is the difference the eye is reacting to,
and it is not a calibration error.

The gap has two parts, and only one of them is software:

| | gamut area |
|---|---|
| what we render for P3 content today | 1.004× sRGB |
| what this panel could render (clamp off, native) | **1.106×** |
| what the MacBook's screen renders | **1.35×** |

- **1.004 → 1.106 is ours.** The clamp squashes everything to sRGB because niri applies one
  correction to the whole screen. Recovering it for wide-gamut content needs per-surface
  colour management. niri 26.04 has none — the running binary contains `zwlr_gamma_control`
  and no colour-management protocol at all (searched for `wp_color_manager_v1`,
  `wp_color_management_surface`, `xx_color_manager`, `frog_color_management`).
- **1.106 → 1.35 is the panel.** This LG is a 1.11× sRGB display, not the ~95 % DCI-P3 its
  EDID claims (§14.6). No software reaches it. Saturated colour on the MacBook's own screen
  will always be stronger than anything this monitor can produce.

## Full numbers, clamp ON

| | 2026-08-25 22:03 | 2026-08-26 06:10 |
|---|---|---|
| ColorChecker mean ΔE00 | 0.98 | 1.05 |
| ColorChecker max ΔE00 | 1.33 | 1.48 (CC14 green) |
| green primary d_xy (unsubtracted) | 0.0014 | **0.0006** |
| red / blue | 0.0022 / 0.0008 | 0.0026 / 0.0006 |
| cyan / magenta / yellow | 0.0024 / 0.0033 / 0.0015 | 0.0041 / 0.0048 / 0.0013 |
| white Δu'v' from D65 | 0.0011 | 0.0020 |
| contrast | 917:1 | 903:1 |
| shadow worst Δu'v' | 0.0036 | 0.0035 |

**The regression is the panel, not the build.** Nothing changed between the two runs except
seven hours: clean white moved 0.3111,0.3274 → 0.3103,0.3261, d_xy 0.0019. That drift costs
about 0.07 ΔE00 on the mean and it is the same size as the entire remaining white-point
error. **The calibration is now tighter than the monitor holds overnight**, which is the
practical floor for a static correction.

## Everything else reproduced

- **Two bright channels are not additive**, confirmed a second time: yellow luminance ratio
  **0.9899**, cyan **0.9894**, each with d_xy 0.003 — against 0.9900 / 0.9898 last night.
  This is the secondaries' residual and no CTM or 1-D LUT expresses it.
- **Crosstalk at the derived codes 39/67**: R ×0.7627, B ×0.9227, against ×0.7881 / ×0.9103
  at 35/65. Red's starvation continues to worsen as its drive falls, which is the trend the
  correction was built on.
- **Cyan's dim-channel ratio reads 1.5572 again** — above 1, which starvation cannot produce.
  It reproduced, so it is a systematic artefact of extracting a 0.5 cd/m² difference from
  ~140 cd/m² totals, not a one-off. Still not a finding.
- Shadow ramp and contrast unchanged.

## The correction to the record

**The MacBook has not been sold.** It answers on the LAN in 0.4 ms and on the tailnet in
1.2 ms (`174-macbook-pro-2024`, macOS, active). The subsystem has asserted since 2026-08-15
that it was leaving and that a single 2026-08-16 reading is the only reference left; two
tools and the device-manager option description had hardened that into a reason not to
re-measure. Corrected in place. See `2026-08-26_mac-into-the-lg.md` for the comparison this
makes possible and which has never been run.
