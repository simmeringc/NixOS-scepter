# LG "HDR 4K" (DP-3) — 2026-08-20, clamp ON + white fold, first corrected-meter session

First session with a spectral correction loaded, and the first measurement of the
§17.8 white-folded CTM (live since the 2026-08-19 relogin). Comparable to
2026-08-18 `00-srgb-patches.txt` (clamp on, pre-white-fold, `-y l` generic) with
the caveat that the correction changes the meter's interpretation, not the panel:
cross-session deltas mix the CTM change and the correction change. The white
comparison table below isolates the correction side.

## Instrument

- **Meter:** Calibrite Display Pro HL (CCDIS3HL), `0765:5020`, an i1d3.
- **Software:** ArgyllCMS 3.4.1.
- **Spectral correction: `lg-27up850n-w-i1-pro-2.ccss`** (this directory), from the
  DisplayCAL corrections database via the app endpoint (runbook §0a), contributed
  for a 27UP850N-W against an i1 Pro 2. `DISPLAY_TYPE_REFRESH YES`, so the
  instrument ran in refresh mode, unlike the `-y l` sessions.
- **Command:** `run-lg-session.py --ccss ...` → `spotread -e -x -X <ccss> -Y a`.

## Correction selection (white patch, clamp on, night light off, same sitting)

Six same-model-class corrections from the database, all read against the same
panel state. Target column is the §17.8 white target (0.3149, 0.3383):

| correction | reference | Y cd/m² | x | y | Δtarget x | Δtarget y |
|---|---|---|---|---|---|---|
| generic `-y l` (start) | — | 100.0 | 0.3130 | 0.3354 | −0.0019 | −0.0028 |
| 27UN880-B by 4KM | i1 Pro 2 | 100.4 | 0.3154 | 0.3316 | +0.0005 | −0.0067 |
| 27UP850-W WG | i1 Pro 2 | 100.5 | 0.3160 | 0.3313 | +0.0011 | −0.0070 |
| 27UP850N-B WG User | i1 Pro 2 | 100.6 | 0.3158 | 0.3313 | +0.0009 | −0.0070 |
| 27UP850N kolerby | ColorMunki | 100.7 | 0.3159 | 0.3307 | +0.0010 | −0.0076 |
| **27UP850N-W (chosen)** | i1 Pro 2 | 100.7 | 0.3156 | 0.3309 | +0.0007 | −0.0074 |
| HDR 4K 27UN880-B 2026 | i1 Pro 2 | 100.6 | 0.3149 | 0.3310 | −0.0000 | −0.0073 |
| generic `-y l` (end, stability) | — | 100.3 | 0.3127 | 0.3347 | −0.0022 | −0.0036 |

The six corrections agree to 0.0011 in x and 0.0009 in y across different
contributors, models, and reference spectrometers — a credible cluster. The
chosen file sits mid-cluster. Generic start/end readings agree, so the panel
held still for the comparison.

## Display and machine

- Same LG, serial `0x0006359D`, DP-3, 3840×2160, scale 1.5. RTX 5080,
  NVIDIA 595 open modules, NVIDIA-primary.
- **sRGB clamp ON with the §17.8 white-folded CTM** (scales R 0.930843 /
  G 1.0 / B 0.788525 on the §16.4 matrix), live since the 2026-08-19 relogin;
  journal `applying mode Clamp` + `CTM set` this boot, mode file `clamp`.
- **Night light OFF for the session** (Noctalia `nightLight.enabled=false`),
  restored to enabled+forced 3100 K afterwards.
- Brightness 32/100, contrast 70, preset 6500 K, gains 50/50/50 (unchanged
  from 08-18; read-only — **no color DDC writes this session**, per §17.6).
- **After the session, same evening: brightness pinned at 20/100 = 74.4 cd/m²**
  (operator default, target 75), closed-loop over VCP `0x10` (the one write this
  panel accepts). Measured points: 18=69.9 (the Mac's level, tried first),
  20=74.4, 21=77.4, 32=100.9. White chromaticity held within 0.001 across the
  whole range. All patch readings in this directory are at 32/100.
- Browser: Chrome app mode, throwaway profile, `--force-color-profile=srgb`,
  fullscreen on DP-3. Room evening, panel on all day.

## Files

| File | Contents |
|---|---|
| `00-srgb-patches.txt` | 43 readings, sRGB set, clamp+white-fold, corrected meter. |
| `lg-27up850n-w-i1-pro-2.ccss` | The exact correction applied, for the record. |

The white-comparison table above is the record of those readings; the raw logs
that survived the session's overwrites are archived as
`13-white-ccss-comparison-raw.txt` (four of the eight configurations) and
`14-brightness-loop-75-raw.txt` (the 75-target loop; the earlier 69.8 loop
reused the same log path and was overwritten).

## Headline findings

- **The §17.8 white fold is live and lands Δu'v' ≈ 0.0020 from D65** under the
  corrected meter ((0.3156, 0.3311), ~6340 K, 100.7 cd/m²). The literal §17.8
  target (0.3149, 0.3383) is not met in y (−0.007), and should not be chased:
  that number is the Mac's white through an *uncorrected* meter on a mini-LED
  panel, where the correction-sized error lives. With the correction loaded,
  the panel's white is effectively on D65, which is the sRGB spec white. White
  is done; do not iterate the CTM scales toward the stale target.
- Uncorrected-vs-corrected on identical hardware state: the generic reading
  differs from the cluster by (−0.0027, +0.0042) in xy — the size of the meter
  error §14.2b predicted, now measured directly.
- **43-patch run: mean ΔE00 1.13, max 1.89 (CC14 green), 0 of 24 over 2.0.**
  White in-run (0.3155, 0.3308), 6344 K, Δu'v' 0.0019 vs D65, repeatability
  0.03%, contrast 698:1, gamma tracking 2.05–2.24. Residual concentrates in
  green (primary d_xy 0.0152, y 0.6144 vs 0.600) and yellow (0.0095) — the
  §17.5 OETF-mismatch signature, unchanged. Full analysis: results doc §18.
