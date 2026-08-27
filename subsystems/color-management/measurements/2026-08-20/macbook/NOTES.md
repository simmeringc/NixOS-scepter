# MacBook — 2026-08-20, the LIVED white: True Tone + Night Shift, as actually used

> **Reattributed 2026-08-26.** This file said "f.lux" throughout. The operator runs the
> built-in Night Shift; f.lux is not installed. The readings are unchanged — only the name of
> the layer that produced them. It matters because Night Shift is colorimetric, so nothing on
> the Mac reaches this white by multiplying a gamma ramp. Results doc §36.

The one capture the 2026-08-16 session did not take: the Mac in the exact state the
operator looks at every evening — **True Tone ON and Night Shift ON at the lived setting**.
This is the white the desktop's night light is now matched to. The 08-16 session's
`05-truetone.txt` was True Tone only; tonight's readings showed Night Shift dominates.

## Instrument

- **Meter:** Calibrite Display Pro HL (CCDIS3HL), `0765:5020`. ArgyllCMS 3.4.1.
- Sensor held to the MacBook panel showing the white patch of `patch-display.html`,
  same protocol as 08-16. Three readings per run, spread 0.00 in Y.

## Conditions

- True Tone ON, Night Shift ON at the operator's normal setting (Night Shift's slider position not
  recorded — the reading IS the record), normal evening room light. Same room as every
  other session.
- Mac brightness slider at the operator's normal position (not recorded numerically;
  same caveat as above — the luminance below is the lived value).

## Files

| File | Correction | White |
|---|---|---|
| `00-lived-white-generic.txt` | none (`-y l`) | (0.4507, 0.4176), 41.6 cd/m² |
| `01-lived-white-miniled-ccss.txt` | `apple-mbp14-m1-miniled.ccss` | **(0.4557, 0.4108), ~2760 K, 41.8 cd/m²** |
| `apple-mbp14-m1-miniled.ccss` | the correction applied in `01`, for the record | |

The CCSS is "MacBook Pro 14 inch M1 2021 - Mini Led" from the DisplayCAL corrections
database (ColorMunki reference; fetched via the app endpoint, runbook §0a). Correction
shift on this panel: (+0.0050, −0.0068) in xy versus generic — the same order as every
other uncorrected-meter error in this project.

## What it was used for

`01`'s corrected white is the target the desktop night light was retuned to the same
evening: wlsunset input **3144** lands the LG's composite white at (0.4552, 0.4180),
41.1 cd/m² (x −0.0005, luminance −2 %, y +0.0072 — wlsunset's locus runs slightly
greener than Night Shift's at this depth). The retune loop's raw readings are
`../lg-dp3/10-nightlight-retune-white.txt` — the final 3144 loop only (six readings,
inputs 3000/3300/3144); the earlier True-Tone-only 5376 loop reused the same log path
and was overwritten, so its readings survive only as the numbers in results doc §18.6.

Reference chain for the future: clean Mac white = `../2026-08-16/macbook/00`
(0.3149, 0.3383, 69.8); True Tone only = `05` there (0.3430, 0.3614, 63.9); lived
TT+Night Shift = here, (0.4557, 0.4108), 41.8. Three states, three documents, one panel —
if the Mac is gone when this is read, these numbers are all that remains of it.
