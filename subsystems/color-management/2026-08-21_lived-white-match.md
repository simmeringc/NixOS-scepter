# 2026-08-21_lived-white-match.md: the lived white, held exactly

The record of one night (2026-08-20 evening into 08-21): the desktop's warm evening
state was matched to the MacBook's actual lived look — True Tone plus Night Shift — to
within meter noise on both color axes and 1 % in brightness, verified by moving one
instrument between the two panels a minute apart. Along the way the night light's
temperature dial was retired for a per-channel gamma holder, and brightness became a
two-mode setting. Derivation narratives live in
[`2026-07-05_srgb-clamp-results.md`](./2026-07-05_srgb-clamp-results.md) §18.5–§18.7;
this document is the operational record: every constant, every measured anchor, and
what is and is not possible after the meter leaves.

**The meter (Calibrite Display Pro HL) is being returned.** Everything below is
written for that future: these numbers can never be re-measured on this hardware.

**Amended 2026-08-22: the return date is 20 days out, and the sensor is still
connected.** §5's escape clause is therefore live, and §4's item 1 has been built —
see [`2026-07-05_srgb-clamp-results.md`](./2026-07-05_srgb-clamp-results.md) §19. Until
the meter actually ships, treat §5's "impossible forever" list as *not yet* in force.

**Amended 2026-09-04: the meter has been returned** (`warm-pointer.nix` and
`subsystems/cursors/2026-08-28_pointer-warmth-baked.md` both record it gone), so §5 is in
force: nothing below can be re-measured on this hardware.

---

## 1. The state, and the constants that define it

Live as of 2026-08-21, all meter-verified:

| Layer | Value | Where it lives |
|---|---|---|
| Base calibration | §16.4 matrix × §17.8 white scales (CTM) + sRGB DEGAMMA/GAMMA | patched niri binary |
| Warm layer | gamma-hold multipliers **R 1.0000 / G 0.7013 / B 0.4337** (encoded, wlr ramp) | user unit `gamma-hold` |
| Brightness, warm mode | OSD `0x10` = **21** → base 77.4 cd/m², on-glass **41.7** | panel-resident |
| Brightness, clean mode | OSD `0x10` = **18** → **69.9** cd/m² | panel-resident |
| Warm-layer transmission | **0.539** of base luminance | derived, stable across OSD levels |
| Noctalia night light | `enabled` follows the warm-layer state file | settings.json |

**Amended 2026-09-04.** The table is the 2026-08-21 state and three things in it have moved.
The multipliers were re-solved on glass 2026-08-26 to **R 0.9854 / G 0.6762 / B 0.4046**
(`warm-layer.nix` defaults, what `warmth-reset` restores; the module's option text says their
anchors are tabulated here — they are not, they are in results doc §30). The brightness
presets are **21 warm-matched / 16 clean-matched** (`device-manager.nix` `brightnessPresets`,
re-measured 2026-08-26), and the panel sits at **16**. And since 2026-08-28 the LG's warmth is
not this ramp at all: the clamp's mode `warm` carries it as a CTM and `gamma-hold` holds
DP-3 at unity (`warmLayer.outputDefaults."DP-3" = "1.0 1.0 1.0"` in the host). The
`warmth-set 1.0000 0.7013 0.4337` below is the 2026-08-21 triple.

**Superseded 2026-08-21 by the packaged module.** The transient `gamma-lived` unit and the
two-command mode switch below are gone; §4's rebuild list is done. `gamma-hold` is a real
package and a login-bound user service in
[`modules/features/desktop/niri/warm-layer/`](../../modules/features/desktop/niri/warm-layer/),
driven from Device Manager's Color page, and the choice is persisted in
`~/.config/niri/warm-layer` so a relogin reproduces it. Design:
[`device-management/2026-08-21_display-warmth-controls.md`](../device-management/2026-08-21_display-warmth-controls.md).

What the switch is now:

```
device-manager warmth-engine off | gamma-hold | night-light
device-manager warmth-set 1.0000 0.7013 0.4337     # per channel, bounded [0.05, 1.0]
device-manager warmth-reset                        # back to the measured set
device-manager set-brightness 18|21                # independent, never moved by the above
```

What it was, kept because it is what to type when the app is not available:

```
clean:  systemctl --user stop gamma-hold && ddcutil setvcp 10 18 --bus 9
warm:   ddcutil setvcp 10 21 --bus 9 && systemctl --user start gamma-hold
```

`gamma-hold` source: [`gamma-hold.c`](../../modules/features/desktop/niri/warm-layer/gamma-hold.c),
built by the module beside it (a copy still sits in `tools/`, where it was written).
Ramps revert when the process exits, and only one gamma client can hold an output — the
CLI releases the incumbent before acquiring, because which client wins is compositor
policy rather than protocol.

**The i2c bus is 9, not 8.** The driver renumbered it between 2026-08-18 and 08-21; use
`ddcutil detect` rather than a remembered number, or `device-manager`, which discovers it.

## 2. The measured anchors (the data escrow)

Every white this work rests on, with the correction used — these are the numbers a
future without the meter must trust:

| State | x | y | cd/m² | Correction | Evidence |
|---|---|---|---|---|---|
| Mac clean (TT/Night Shift off) | 0.3149 | 0.3383 | 69.8 | none (`-y l`) | `measurements/2026-08-16/macbook/00` |
| Mac True Tone only | 0.3430 | 0.3614 | 63.9 | none | `2026-08-16/macbook/05` |
| **Mac lived (TT + Night Shift)** | **0.4557** | **0.4108** | **41.8** | Apple mini-LED ccss | `2026-08-20/macbook/01` |
| LG clean composite (OSD 20) | 0.3155 | 0.3308 | 74.4 | LG ccss | `2026-08-20/lg-dp3/00` |
| **LG warm final (OSD 21)** | **0.4551** | **0.4104** | **41.7** | LG ccss | `2026-08-20/lg-dp3/12` |
| Mac lived, same minute | 0.4552 | 0.4107 | 42.1 | Apple ccss | `2026-08-20/macbook/02` |

The last two rows are the closing cross-check: one instrument, both panels, sixty
seconds apart — Δ(0.0001, 0.0003), ΔY 1 %.

**Correction 2026-08-26: the Mac's second warm layer is Night Shift, not f.lux.** The
operator confirmed the lived Mac runs **True Tone + the built-in Night Shift**, and f.lux is
not installed. Every measurement in this document stands — the white was metered, not
inferred — but the attribution was wrong wherever it appeared, and it mattered: **both of
Apple's layers are colorimetric** (True Tone in the display pipeline, Night Shift computed in
CIE xyY and composited through Core Image), so the Mac reaches this white with no gamma-LUT
multiply anywhere. Ours reaches the same white with nothing else. See results doc §36.

Supporting ladders and dial truths, all measured 2026-08-20/21:

- **LG brightness ladder** (OSD `0x10` → clean-state cd/m²): 18 = 69.9, 20 = 74.4,
  21 = 77.4, 32 = 100.9. Chromaticity holds within 0.001 across the ladder, so
  brightness moves are calibration-safe. `0x10` is the ONE DDC write this panel
  accepts (§17.6: color VCP writes corrupt the panel until a modeset).
- **Dials are nominal, everywhere.** The Mac's lived white measured 2762 K. (The "3100"
  figure once recorded beside this was attributed to a numeric dial the Mac does not have —
  Night Shift is a Less/More Warm slider. The 2762 K is a measurement and stands; the dial
  number does not.)
  wlsunset input → LG glass: 3000 → (0.4665, 0.4205), 3144 → (0.4552, 0.4180),
  3300 → (0.4441, 0.4150), 5100 → (0.3517, 0.3637), 5376 → (0.3429, 0.3569),
  5600 → (0.3359, 0.3507). Roughly: output CCT ≈ input − 300–400 K at the warm end.
- **gamma-hold multiplier → glass** (encoded multipliers on the calibrated base,
  OSD 20): (1.0, 0.6890, 0.3784) → (0.4698, 0.4208) 38.9 cd/m²;
  (1.0, 0.7020, 0.4542) → (0.4506, 0.4049) 40.2; (1.0, 0.7019, 0.4251) →
  (0.4570, 0.4126) 40.1; final (1.0, 0.7013, 0.4337) → (0.4553, 0.4102) 40.1.
  The encoded→light exponent through DEGAMMA→CTM→GAMMA is not a clean 2.2 — a
  first-principles prediction missed by +0.014 in x and the meter loop closed it.
- **Spectral corrections**: the LG's (`2026-08-20/lg-dp3/lg-27up850n-w-i1-pro-2.ccss`)
  and the Mac's (`2026-08-20/macbook/apple-mbp14-m1-miniled.ccss`) are both committed.
  Six same-model LG candidates clustered to 0.0011 in xy (table in that session's
  NOTES); uncorrected-vs-corrected error on the LG: (−0.0027, +0.0042).

## 3. Why the dial died: the two-axis lesson

wlsunset's best (input 3144) matched x exactly and missed y by +0.0072 — a green
tint, visible in a side-by-side of whites, and structural: a temperature dial moves
along one fixed curve, and tint is perpendicular to it. The fix was per-channel
multipliers (two axes), solved from the §18 measured primaries and locked by a meter
loop. The loop's first refinement pass diverged to a green screen in one step — the
white-balance coefficients belong in the contribution matrix only, never multiplied
into the corrected scales — and any future glass-feedback solver should keep the
best-point restore and divergence guard the final loop has.

## 4. What a relogin does, and the rebuild-day list

**No longer true as of 2026-08-21.** A relogin used to kill the transient `gamma-lived`
and let `noctalia-nightlight.nix` reseed forced-3144 wlsunset — the close-but-tinted
fallback — leaving the screen ~5 % brighter than the matched state until the modules
landed. The modules have landed: `gamma-hold` is a login-bound user service and the night
light now *follows* the warm-layer state file instead of forcing itself on, so a relogin
reproduces the last choice. OSD brightness is panel-resident and never moved.

Rebuild-day work, in order:

1. ~~**§17.5 green LUTs** in the niri patch (the last content-color lever).~~
   ~~**Built 2026-08-22, awaiting one measurement session**~~ **Built 2026-08-22, live and
   measured 2026-08-23 — results doc §21, and it holds.** Below, results doc §19. Two
   corrections came out of building it: it is a deep-shadow neutrality fix, not the gamut
   fix §17.5 advertised (whose 15 % figure assumed a pure 2.2 panel the ramps disprove),
   and it moves the warm layer's white by only d_xy 0.0002, so those multipliers need no
   re-fit. The curve is runtime-switchable (`~/.config/niri/srgb-clamp-response`), which
   is what lets the session A/B it on one panel state.
2. ~~**gamma-hold as a real module**: package the binary, permanent user service with
   the multipliers, retire the wlsunset seed in `noctalia-nightlight.nix`.~~
   **Done 2026-08-21** — `modules/features/desktop/niri/warm-layer/`.
3. ~~**The mode toggle**: one command wrapping `gamma-lived` stop/start + the OSD pair.~~
   **Done 2026-08-21**, and deliberately not as one command: brightness and warmth are
   separate dials because the ladder showed they do not interact (chromaticity within
   0.001 across it). `device-manager warmth-engine` and `set-brightness`, both on the
   Device Manager pages.

## 5. What the meter's return closes, and what it does not

Once the sensor ships back:

- **Impossible forever**: re-measuring any anchor above; verifying the green-LUT fix
  on glass; retuning to any *new* target (a different panel, a changed preference).
  The §17.5 fix will land on derivation alone — its inputs (the §18 gray ramp and
  primaries) are committed, but its result will be checked by eye, not instrument.

  **Amended 2026-08-22:** the second clause no longer holds. The return date is 20 days
  out and the fix is built, so it *can* be verified on glass — see results doc §19.6 for
  what that session has to measure (a fine low-end gray ramp; the 43-patch run will show
  nothing). This entry becomes true again only once the sensor ships.

  **Amended 2026-08-23:** that session ran, and the escrow's anchors were re-measured with
  it. The lived white reads **(0.4556, 0.4112)** against the Mac's (0.4557, 0.4108) — the
  match in §2 survives three days and a transfer-curve change. What did move is luminance:
  **40.4 cd/m² where the ladder was set to land 41.7**, because white at 32/100 has dropped
  5 % since 2026-08-20 (results doc §21.5). **Dead-reckoning along the recorded brightness
  ladder is therefore the one "still possible" below that has decayed** — the ladder's
  chromaticities hold, its cd/m² no longer do. The green-LUT clause above is now closed by
  measurement rather than derivation.
- **Still possible**: reconstructing the exact current state from this document
  (every constant is here); dead-reckoning small adjustments along the recorded
  ladders (brightness by OSD step, warmth by multiplier ratio); a fresh calibration
  later by renting or re-buying an i1d3-class meter, for which both ccss files are
  already in the tree.

If the return date can slip past logout day, one final session (relogin with the
green LUTs, one 43-patch run, one white check) would close the entire project with
every change instrument-verified. That is the single highest-value hour left in the
sensor.

**Spent, 2026-08-23.** It bought more than the plan above: both transfer curves A/B'd on
one panel state, the 43-patch run, the white check, and the lived state end to end. Every
change in this project is now instrument-verified.

## 6. File map

| File | Contents |
|---|---|
| `2026-07-05_srgb-clamp-results.md` §18.5–§18.7 | full derivations and narrative |
| `measurements/2026-08-20/lg-dp3/10..14` | retune loops, exact-white loop, cross-check, ccss comparison raws, brightness loop |
| `measurements/2026-08-20/macbook/` | lived-white captures + Apple ccss + cross-check |
| `modules/features/desktop/niri/warm-layer/` | the packaged holder, its login service, and the layer model |
| `tools/gamma-hold.c` | where the holder was written; the module carries the built copy |
| `tools/derive-response.py` | the panel's tone response from the gray ramps, and the patch's knots |
| `modules/features/desktop/niri/noctalia-nightlight.nix` | the wlsunset engine, now following the state file rather than forcing itself on |
| `subsystems/device-management/2026-08-21_display-warmth-controls.md` | the control surface: dials, seams, health, costs |
