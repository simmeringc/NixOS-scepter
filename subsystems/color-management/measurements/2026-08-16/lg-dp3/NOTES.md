# LG "HDR 4K" (DP-3) — 2026-08-16

Same meter, same evening, same room as `../macbook/`. That pairing is the whole
point of the session and cannot be redone once the MacBook ships.

## Instrument

- **Meter:** Calibrite Display Pro HL (CCDIS3HL), `0765:5020`, an i1d3.
- **Software:** ArgyllCMS 3.4.1.
- **Command:** `spotread -e -x -y l -Y a <logfile>`, driven by
  `../../tools/run-lg-session.py` (which fires the meter and advances the page
  itself; the screen is fullscreen and unreadable throughout).
- **Spectral correction: NONE.** `-y l` is the generic non-refresh type. No
  mini-LED, OLED, or WLED-PFS type exists in this instrument as shipped and
  nixpkgs' argyllcms carries no `.ccss`. Expect ~ΔE 2–3 of absolute error,
  concentrated in white and in fully saturated primaries. See results doc §14.2b.

## Display and machine

- **LG Electronics "LG HDR 4K", serial `0x0006359D`**, 27" (600×340 mm), on DP-3,
  3840×2160 @ 59.997, scale 1.5. RTX 5080, NVIDIA 595.80 open modules.
- **sRGB clamp OFF** — stock nixpkgs niri, no patch. Verified by reading the
  running binary for the patch's string literals, not by the journal (see below).
  This is the native-panel measurement condition of results doc §14.4.
- **Night light OFF for the duration.** Normally Noctalia's, forced 3100 K and
  effectively 24/7, writing `GAMMA_LUT` continuously. Disabled via
  `~/.config/noctalia/settings.json` (pkill does not work, Noctalia respawns it),
  10 s settle after the ramp cleared, restored to `enabled=true` afterwards.
- **Brightness: whatever the OSD was set to**, unrecorded, because `ddcutil` is
  not installed on this host and the LG's brightness is OSD-only. Measured white
  came out at **103.2 cd/m²**, which is the authoritative record.
- **Browser:** Chrome in app mode, throwaway `--user-data-dir`, `--disable-extensions`,
  `--force-color-profile=srgb`, fullscreen on DP-3.
- Room dark, panel warmed up, matching the MacBook session.

## Files

| File | Contents |
|---|---|
| `00-srgb-patches.txt` | 43 readings, sRGB set in page order. |
| `01-p3-patches.txt` | 9 readings, `color(display-p3 …)` set. **A diagnostic, not a gamut measurement** — see below. |

## Validity checks

- **Repeatability 0.08%** — white and gray 100% are the same patch 18 readings
  apart: 103.23 vs 103.31 cd/m². Same noise floor as the MacBook session.
- **Patch alignment verified.** Black and gray 0% both read 0.1410 cd/m² (this
  panel has a real black floor, unlike the Mac's, which sat under the meter's
  noise), the ramp is monotonic, and the primaries land in the right quadrants.
- **Chrome was NOT colour-managing, and this was tested rather than assumed.**
  `01-p3-patches.txt` exists solely to establish it: P3-tagged primaries rendered
  within **0.0002** of the sRGB-tagged ones, an order of magnitude below the
  0.0020 noise floor. Chrome therefore clamps `color(display-p3)` to sRGB and
  sends raw codes to the panel, so `00-srgb-patches.txt` is the **native panel
  gamut** and not a managed rendering of it.

  This mattered because the first read of the sRGB run looked like a
  color-management artifact: the primaries landed near sRGB rather than near the
  EDID values, and LG red sat 0.0026 from Mac red, which is suspiciously close.
  It is not an artifact. The panel really is that narrow.

## A correction to the documented clamp check

Results doc §8 says to confirm the clamp state with
`journalctl -b 0 | grep srgb-clamp`. **That check is broken on this host and
reads as a false positive.** LAUREL audits every executed command, so any shell
command naming an `srgb-clamp` file — including the ones written while preparing
this session — lands in the journal and matches. `run-lg-session.py` instead
looks for the patch's own string literals in the running niri binary, which is
ground truth.

Analysis is in `../../2026-07-05_srgb-clamp-results.md` §14.6. This directory
holds evidence, not conclusions.
