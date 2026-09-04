# Matching the Mac: where this actually stands

> **Status 2026-09-04: the state below is superseded by results doc §38 (2026-08-27).** The
> daily mode is `warm`: no gamut clamp, the warmth carried as a CTM, gamma-hold's ramp at
> unity on DP-3. The monitor reads brightness **16**, sharpness **100**. Read §38 and
> `measurements/2026-08-27/niri-warm-ctm/NOTES.md` for that state; the block below is the
> 2026-08-26 position, and its tables are amended inline where they no longer hold.
>
> **Status: THE GOAL IS ALREADY MET — and the premise behind it was wrong (2026-08-26).**
> The one-panel comparison ran: same LG, same picture mode, two computers. **Mac → LG
> measures ColorChecker mean ΔE00 2.76 with 15 of 24 patches visibly off; this machine → LG
> measures 1.00 with none.** We render this monitor about three times more accurately than
> macOS does. The Mac's advantage was its PANEL, never its colour management — see results
> doc §35 and `measurements/2026-08-26/lg-dp3-from-mac/NOTES.md`. Monitor is in Custom at
> **sharpness 80** (the OSD steps in tens; 100 measured marginally better but reads
> over-sharp, and the gap is under the drift floor). Brightness and warmth are matched and
> in the config. **Settled 2026-08-27: stem darkening is on, seen, and kept**, with an
> explicit curve — the toggle alone measured as doing nothing, and the curve is worth +11.3%
> ink. Sharpness is therefore no longer blocked and can be retuned whenever wanted. See
> `subsystems/typography/2026-08-15_font-improvements.md`.
> The Custom Game detour is closed — see results doc §34. The monitor is back in **Custom**
> with **sharpness raised to 100**, which is what "the text is easier to read" was actually
> about; it costs no measurable colour accuracy and, unlike the mode, does not collapse the
> panel's correctability. Everything below about colour accuracy was measured in Custom and
> **stands**. Brightness and warmth are matched and in the config.


The chronological record is `2026-07-05_srgb-clamp-results.md`, now thirty sections long.
This document is the short answer to the question that record exists to serve: **does the LG
look like the Mac, and where does it not.** Numbers here are measured, not derived; each one
points at the session that produced it.

## The state this calibration assumes

Every number in this subsystem is only true for the machine in this exact configuration.
Verify against this before trusting a measurement or deriving anything new; a mismatch means
the calibration is aimed somewhere the panel no longer is, and **nothing in software will
notice** (§23 lost three days to exactly that).

### The monitor, over DDC — readable, and verified 2026-08-26

| VCP | setting | value |
|---|---|---|
| `0x15` | **picture mode** | **`0x0b` = Custom** (NOT `0x0e` = Custom Game) |
| `0x10` | brightness | **16** (_amended 2026-09-04_; 21 when written, which landed the Mac's 41.80 cd/m² with the warm layer on the ramp) |
| `0x12` | contrast | 70 |
| `0x14` | colour preset | 6500 K (`sl=0x05`) |
| `0x87` | sharpness | **100** (_amended 2026-09-04_; 80 when written) — a preference, not a calibration input (see below) |

    ddcutil getvcp 0x10 0x12 0x14 0x15 0x87

`0x15` and `0x87` are **not in the panel's capability list** but read and track correctly in
Custom. **In Custom Game they do not** — that mode locks controls and DDC reports values that
are not in effect, which is how `0x87` read 50 while the panel was using 100.

### The monitor, OSD only — invisible to DDC, so it must be checked by eye

| | value | why it matters |
|---|---|---|
| **Super Resolution+** | **Off** | LG's edge enhancement, separate from sharpness. |
| **Black Stabilizer** | **50** | Custom Game runs 60, which lifts black 0.1157 → 0.1379 and is a real tone change. |
| RGB gains | 50 / 50 / 50 | Never written — DDC colour writes fail here and corrupt the panel until a modeset (§17.6). |

### The pipeline

_Amended 2026-09-04: rewritten to the live state (results doc §38, since 2026-08-27). As
written on 2026-08-26 it read mode `clamp`, gamut matrix rows 0.881129 / 1.000000 /
0.924822, and `gamma-hold` at R 0.9854 / G 0.6762 / B 0.4046 with `atReference: true`._

| | value |
|---|---|
| niri | 26.04 with the `srgb-clamp` patch, running **and** in the unit |
| clamp mode | `~/.config/niri/srgb-clamp-mode` = `warm`; `niri-srgb-clamp.nix` seeds it when the file is absent |
| response curve | `srgb-clamp-response` **absent**, which the patch reads as Measured |
| journal confirms | `srgb-clamp: applying mode Warm, response Measured` |
| CTM | the warm matrix, row sums 1.013 / 0.504 / 0.144 — no gamut clamp. Source: the patch's baked `WARM` constant; `~/.config/niri/srgb-clamp-matrix` overrides it when present and is absent since the 2026-09-03 reinstall |
| warm layer | `gamma-hold` at unity on DP-3: the host's `warmLayer.outputDefaults."DP-3" = "1.0 1.0 1.0"` (state file line 2) overrides the global R 0.9854 / G 0.6762 / B 0.4046 there |

The matrix and the warm multipliers are both in the config and evaluate from the flake, so a
rebuild reproduces them. **The clamp constants only go live at a login** — the store path is
baked into `ExecStart`, so a switch alone never activates a patch change.

    grep -ao '/nix/store/[a-z0-9]*-niri[^/]*' /proc/$(pgrep -x niri)/maps | sort -u
    journalctl --user -b -u niri.service | grep 'srgb-clamp: applying'
    device-manager warmth --json

### What is a calibration input and what is taste

**Inputs** — change any of these and the calibration is invalid until re-derived: picture
mode, contrast, colour preset, RGB gains, Black Stabilizer, and the panel itself.

**Not inputs** — free to change: **brightness** (chromaticity is invariant across the range,
transmission flat to 1 part in 5000 over OSD 16/17/19/21) and **sharpness** (measured at 50,
80 and 100 with every flat patch unchanged; it is pure edge overshoot and touches nothing the
colour work depends on).

## How this subsystem is laid out

Six weeks of work and it had no map. Statuses are deliberately absent here — every document
opens with its own and that block is the only copy, per the repo README.

### Documents, and what each is for

| | |
|---|---|
| `2026-06-22_srgb-clamp-design.md` | The original design: what a CTM clamp is and why one was built. |
| `2026-07-05_srgb-clamp-results.md` | **The chronological record**, 33 sections. Every derivation, measurement and correction in order. Long by design — it is the audit trail, not the answer. |
| `2026-08-16_capture-runbook.md` | The procedure for a patch session, including the manual flow for a display this machine does not drive. |
| `2026-08-20_compositor-color-landscape.md` | What other compositors do about colour management, and when niri might. |
| `2026-08-21_lived-white-match.md` | The warm layer: every white this work rests on, tabulated with which correction produced it. |
| `2026-08-26_mac-into-the-lg.md` | Procedure for the one-panel comparison. Run 2026-08-26: results doc §35, `measurements/2026-08-26/lg-dp3-from-mac/`. |
| **`2026-08-26_matching-the-mac.md`** | **This file — the entry point.** Where the match stands and what is left. |

**Read this file first, then the results doc only for the evidence behind a specific claim.**

### Measurements

`measurements/<date>/<subject>/`, one directory per sitting, `NOTES.md` in each recording the
conditions — a reading without its conditions is not a measurement. Subjects are `lg-dp3`,
`macbook`, and where a sitting covers two panel states, a suffix (`lg-dp3-customgame`).

Files are numbered in execution order: `00-` the 43-patch sRGB set, `01-` P3, `10-` warm-up,
`20-` shadow ramp, `50-` crosstalk, `61-` clamp-off, `80-`+ ladder and fits, `90-` secondary.
The `.ccss` in use is copied into every session directory, so a run is scoreable years later
without guessing what correction it carried.

### Tools

**Capture** — drive the display and the meter together:

| | |
|---|---|
| `run-lg-session.py` | The session runner. Preflight, night light off, warm layer released and restored, browser fullscreen, capture, restore. `--expect-clamp on` or `off` is checked, not assumed. |
| `measure-server.py` | Serves the page and drives meter + patch with an ack handshake. Verifies the page's drive codes against the shipped matrix. |
| `measure-paced.py` | Manual/paced capture, for a display this machine does not drive — the Mac. |
| `meter.py` | One `spotread` session over a pty. |
| `patch-display.html` | The patch page: sRGB, P3, shadow, crosstalk and secondary sets. |
| `warmup-watch.py` | Holds white and reads until the drift settles, so warm-up is measured rather than waited out. |
| `measure-ladder.py` | Brightness ladder, warm-layer transmission, and the lived white in one sitting. |

**Analysis** — score a run:

| | |
|---|---|
| `analyze.py` | The 43-patch: white, primaries, gray ramp, ColorChecker. **Also the one patch-order source** — every set's order lives here and the drivers read it. |
| `analyze-shadow.py` | The deep-shadow ramp, black-subtracted. |
| `analyze-crosstalk.py` | A dim channel alone versus beside full green. |
| `analyze-secondary.py` | Two bright channels: additive or not. |
| `analyze-native.py` | Clamp-off against clamp-on. |

**Derivation** — produce the constants the patch carries:

| | |
|---|---|
| `clamp_constants.py` | **Reads the live constants out of the patch.** The single source; nothing else may hold a copy. |
| `derive-matrix.py` | Primaries plus white fold to `GAMUT`. Self-checks against a known-good historical derivation before it will run. |
| `derive-response.py` | Gray ramp to `RESPONSE_KNOTS`. `--session <path>` to derive from a chosen run. |
| `derive-crosstalk-fix.py` | Folds measured crosstalk into the matrix, holding every row sum to the LSB. |
| `response_curve.py` | The monotone log-log spline and its inverse, shared by the above. |
| `predict-clamp.py` | Where the clamp *should* land, computed before it is measured. |

**Fitting** — solve against the glass:

| | |
|---|---|
| `fit-warm-layer.py` | Warm multipliers on a measured Jacobian. `--luminance` solves x, y and cd/m² together, which is exactly determined. |
| `trim-luminance.py` | Luminance only, holding the channel ratio, for a target between two OSD notches. |
| `calibrate-white.py` | **Superseded and unusable on this panel** — it solves via DDC colour writes, which fail here and corrupt the panel until a modeset (results doc §17.6). |

**Live** — for hunting settings by eye:

| | |
|---|---|
| `live-crosstalk.py`, `live-readout.html` | Split-screen real-time readout, built for finding OSD settings with the meter running. |
| `gamma-hold.c` | Not a tool — the warm layer itself, built by `modules/features/desktop/niri/warm-layer/`. |

## The comparison that overturned the premise

Run 2026-08-26. One panel, one picture mode, two computers, two runs agreeing to 0.13 %.

| | Mac → LG | this machine → LG |
|---|---|---|
| ColorChecker mean ΔE00 | **2.76** | **1.00** |
| patches over the visible threshold | **15 of 24** | **0 of 24** |
| white | 5081 K, 0.0191 off D65 | 6609 K, 0.0013 off D65 |
| green / yellow | 0.0303 / 0.0344 | 0.0016 / 0.0018 |

**This machine renders this monitor about three times more accurately than macOS.**

Why: macOS corrects the panel only **halfway** — it renders 1.053× against a native 1.107×
where the target is 1.000×. That is a correction aimed at a panel that is not this one, and
§14.6 established the reason: **this monitor's EDID overstates its gamut by 3.3×**, claiming
~95 % DCI-P3 for a panel measuring 1.11× sRGB. macOS builds its profile from what the display
*reports*; this machine's matrix came from what the display *measures*. (Inference: it fits
every number, but the ICC profile itself has not been read.)

**So "The goal, stated properly" below is answered, and not the way it was posed.** Test 2 —
the LG driven by each machine — does not show us behind. It shows us ahead. The Mac was only
ever ahead on its own screen, because of its panel.

And the report that prompted the test — that the LG "looks perfect" driven by the Mac — was
**sharpness**, not colour: the Mac's input sat in Custom Game at sharpness 100 while this
machine's was in Custom at 50. Warm and sharp reads as pleasant. Both halves of that
impression are now measured and neither was colour management.

## The goal, stated properly

Two different things have been called "matching the Mac" and they are not the same test:

1. **The LG against the MacBook's own screen.** Two different panels — a 1.11× sRGB IPS and a
   1.35× mini-LED — bridged by the sRGB standard. Every measurement in this project until now.
2. **The LG driven by this machine against the LG driven by the Mac.** One panel. The
   difference is purely the software.

The user's actual acceptance test is the second one: *"when we plug the Mac into the LG we see
those colours perfectly on the LG."* **It has never been run.** _Amended 2026-09-04: it ran
later that day — results doc §35, `measurements/2026-08-26/lg-dp3-from-mac/`; the header
carries the result._ Procedure in `2026-08-26_mac-into-the-lg.md`; it needs a cable and
fifteen minutes.

This matters because the two tests have different ceilings. Test 1 can never pass on saturated
content — the panels are different hardware. Test 2 can.

## What matches

### Brightness and warmth: exactly

| | this machine | the Mac | difference |
|---|---|---|---|
| brightness | **41.80 cd/m²** | 41.80 | −0.01 % |
| white point | **0.4557, 0.4109** | 0.4557, 0.4108 | **Δu'v' 0.00006** |
| warmth | **2761 K** | 2760 K | +0.8 K |

That colour difference is **51× smaller than the smallest step the eye can detect** and 20×
smaller than the drift the panel does overnight on its own.

Getting both at once needed a solve rather than a dial. The monitor's brightness control is
integer 0–100 and one step is ~2.4 %, so 41.80 falls *between* two notches (OSD 20 = 41.21,
OSD 21 = 42.84). The warm layer's three multipliers are the fine dial, and with three targets
— x, y and cd/m² — against three multipliers the problem is exactly determined.
`fit-warm-layer.py --luminance` solves it on a measured 3×3 Jacobian and converged in one
iteration. Live values, in the config since the 2026-08-26 switch:

    OSD 21, multipliers R 0.9854 / G 0.6762 / B 0.4046

Red is below unity, which the module used to describe as an invariant. It never was — it was
a consequence of only ever solving colour. Hitting a luminance between two notches means
trimming down from the notch above, and that headroom has to come from somewhere.

### Ordinary colour: at or past the reference

For sRGB content the LG now renders a gamut area of **1.003× sRGB** with primaries within
0.002 of spec. The MacBook's own screen renders sRGB at 1.03×. **On ordinary content this
monitor is now more accurate than the machine it was chased against.**

The ColorChecker average still favours the Mac — 0.73 against our 1.05 — and that comparison
is the trustworthy one, because it is measured relative to each screen's own white and so
cancels most of the meter's error. The per-primary comparison is *not* trustworthy across the
two machines: our meter has a spectral correction built for this LG's panel and there is no
such correction for the Mac's mini-LED, so much of the Mac's apparent primary error is
probably the instrument.

## What does not match, and why

### Wide-gamut content — the whole of the visible gap

| | gamut area rendered |
|---|---|
| this machine, ordinary (sRGB) content | 1.003× sRGB |
| this machine, **wide-gamut (P3) content** | **1.004×** — identical |
| this panel's native maximum, clamp off | 1.106× |
| **the MacBook's own screen, same P3 page** | **1.35×** |

Photographs, video and much of the modern web are P3-tagged. We render them exactly as if they
were ordinary content. The gap splits in two and **only half of it is ours**:

- **1.004 → 1.106 is software.** niri applies one correction to the whole screen, so it cannot
  treat a photo differently from a menu bar, and the browser has already converted P3 down
  before scanout because no protocol tells it otherwise. **niri 26.04 has no colour-management
  protocol at all** — verified by searching the running binary for `wp_color_manager_v1`,
  `wp_color_management_surface`, `xx_color_manager` and `frog_color_management`; it carries
  `zwlr_gamma_control` and nothing else.
- **1.106 → 1.35 is the panel and is unfixable.** This LG is a **1.11× sRGB display**, not the
  ~95 % DCI-P3 its EDID advertises — the EDID overstates its excess by 3.3× (§14.6). Custom
  picture mode did not change it. Saturated colour on the MacBook's own screen is beyond what
  this monitor can physically produce.

### Clean-mode white: 268 K cooler, by choice

With the warm layer off we sit at 6598 K and the Mac sits at 6330 K — Δu'v' **0.0063**, which
is visible. This is deliberate: since §18 the clean white has been aimed at the **D65 standard**
rather than at the Mac, on the grounds that the Mac's white was measured with an uncorrected
meter and an uncorrected meter puts most of its error into white. We are 5× closer to correct
(0.0011 from D65 against the Mac's 0.0056).

**Nobody has decided this deliberately as a matching question.** If the goal is "be correct",
it is right. If the goal is "look like the Mac", we are 268 K off on purpose. It only shows in
clean mode; the warm layer swamps it entirely. The Mac→LG test settles it for free, because
there the LG's own correction file applies to both arms.

## Two things the instrument was hiding

### The black floor is the room, not the panel

Measured 2026-08-26: with the screen showing black the meter reads **0.0878 cd/m²**. With the
output disabled and the connector's `dpms` confirmed `Off`, it reads **0.0878 cd/m²** —
identical.

**Every "black level" in this project is room light reflecting off the glass into the meter**,
and the panel's true black is somewhere below it. The consequence: every contrast figure ever
quoted here — 699:1, 903:1, 930:1, 973:1 — is white divided by room light. They are not panel
specifications and they change with the time of day and the lamps. The black *subtraction* in
the analysis tools is unaffected and remains correct, because subtracting that term is exactly
the right thing to do; only the contrast ratios are meaningless.

### The white point drifts, and it is not the room

Clean white at a fixed OSD, three times in twelve hours: 0.3111,0.3274 (22:17) →
0.3103,0.3261 (05:39) → 0.3112,0.3276 (afternoon). It moved out and came back.

Ambient was the obvious suspect and is **ruled out by measurement**: adding the measured room
term to a white reading moves it 0.00009, which is **21× too small**. What is left is
backlight LED temperature (a blue emitter behind a yellow phosphor, the two shifting at
different rates as the junction warms), room temperature, and the meter's own thermal drift.
These cannot be separated without a second instrument.

**The magnitude is Δu'v' 0.0012 — below the 0.002–0.004 threshold for noticing.** An earlier
version of this analysis called it "the same size as our entire remaining error" and implied it
mattered; that was overstated. It is measurable and invisible.

Its real significance is as a floor: **the calibration is now tighter than the panel holds
overnight**, so further static correction has nothing left to buy.

## Which layer owns what, and why the clamp is not a free toggle

Measured 2026-08-26 in all four combinations, white only, OSD 21 throughout:

| | brightness | white | warmth |
|---|---|---|---|
| **A — clamp ON, warm ON** (the lived state) | 41.85 | 0.4555, 0.4109 | **2764 K** |
| **B — clamp ON, warm OFF** | 80.28 | 0.3111, 0.3272 | 6607 K |
| **C — clamp OFF, warm OFF** (raw panel) | 83.37 | 0.3169, 0.3193 | 6338 K |
| **D — clamp OFF, warm ON** | 44.37 | 0.4654, 0.4014 | **2542 K** |

Three separate mechanisms:

- **Brightness is resident in the monitor**, set over DDC (VCP `0x10`), and nothing in the
  compositor touches it. The clamp does cost light as a side effect, though — its row sums
  scale the channels down, so **turning the clamp off makes the panel 3.7 % brighter**
  (B vs C).
- **Warmth is the warm layer**, a `zwlr_gamma_control` client ramp held by `gamma-hold`. It is
  a different mechanism from the clamp and survives the clamp being toggled — D is still warm.
- **Colour accuracy is the clamp**, i.e. the CTM.

**But they are chained, not stacked side by side, and that is the operationally important
part.** The warm multipliers act on the signal *after* the clamp has reshaped it, and they
were fitted with the clamp on. Toggle the clamp and they are applying to a different signal:

**A vs D — same multipliers, clamp toggled — moves white Δu'v' 0.0110 and warmth 2764 K →
2542 K.** That is roughly four times the threshold for noticing, and it does not read as
"less accurate colour"; it reads as the screen going visibly more orange and brighter.

So **the clamp is not a free switch.** An earlier version of this document called it "a
runtime file plus a modeset, no rebuild, so it can be a toggle rather than a decision" — true
of the clamp alone, wrong about the result, because flipping it breaks the warmth match
outright. A real toggle needs a **second set of warm multipliers fitted for the clamp-off
state**, switched together with the mode. That is about ten minutes of measurement with
`fit-warm-layer.py --luminance`, and it has to happen before the toggle is worth offering.

## Text legibility is a typography question, not a colour one

The user's most persistent report was never about colour: **text is easier to read.** That
sent this subsystem to the monitor's sharpness control, which was the wrong instrument, and
the measurement in `measurements/2026-08-26/lg-dp3-sharp100/` says why.

**Monitor sharpness cannot tell text from anything else.** At 50 it is mathematically exact
passthrough; every step above manufactures light that is not in the signal — 15 % at 60, 44 %
at 80, 77 % at 100 — and it does so to photographs and video at the same rate. The response is
**linear**, so there is no setting where the benefit stops costing.

**Font rasterisation is the layer where text can be fixed for free**, and
`modules/features/desktop/fonts.nix` already provides the lever. Its own description of
`stemDarkening`: *"the part of the macOS look that font substitution cannot reach."* macOS
text is heavier and more solid than Linux text, and that weight is much of why it reads more
easily.

| | monitor sharpness | stem darkening |
|---|---|---|
| affects | everything on the panel | glyph rasterisation only |
| fidelity cost | 15–77 % fabricated light at every edge | none |
| reach | whole display | every app — all rasterise through FreeType |
| aimed at | edges in general | the macOS look specifically |

Measured effect is per face: Inter and MesloLG about **9 % more ink**, JetBrainsMono about
**19 %**. Both toggles default off and that is the module's recommendation, not an oversight;
its instruction is to enable **one at a time** and live with it for a day.

**Subpixel antialiasing is not the answer here** and the module establishes that from source
rather than assumption: GTK4 resets the subpixel order regardless of fontconfig, and Ghostty
ignores it entirely, so it would reach only Qt and Chromium and **split the desktop rather
than sharpen it**. It also conflicts directly with this subsystem — the colour it puts into
edges meant to be neutral is then transformed by the sRGB CTM, so **it must never be toggled
during a measurement run**, and the fringes survive into screenshots and the Sunshine stream.

_Settled 2026-08-27; kept for the mechanism, which is still accurate. One claim below is
NOT: "do not judge it from the terminal" is exactly backwards. Ghostty is the ONLY surface
that honours stem darkening — Chromium, Qt Quick and GTK were each measured and none of them
does — so the terminal is not a flattering special case, it is the entire audience._

**Enabling stem darkening needs a RELOGIN, not just a switch.** It is set through
`environment.sessionVariables` → `FREETYPE_PROPERTIES`, which lands in `/etc/pam/environment`;
PAM reads that once at login, and FreeType reads the property at library init. A
`nixos-rebuild switch` writes the file and changes nothing that is already running. **Same
shape as the sRGB clamp** — the switch stages it, the login activates it — by a different
mechanism, so both traps exist independently.

**Do not judge it from the terminal.** Ghostty takes roughly twice the effect (JetBrainsMono
is the heaviest-gaining face) *and* composites in linear space with gamma correction, which
flatters it; Qt, GTK and Chromium do not. It is the surface least like the rest of the
desktop. Prior measurements are in `subsystems/typography/2026-08-15_font-improvements.md`.

**Recommended order: done, and the "live with it a day" half was replaced.** Two processes
with opposing settings can be compared at one instant, which is both faster and more reliable
than a memory of yesterday: `subsystems/typography/tools/stem-darkening-ab.sh`. Stem darkening
is settled, so deciding how much monitor sharpness is still wanted is now unblocked — quite
possibly none, which returns the panel to its one physically exact setting.

## What is left

_Amended 2026-09-04: items 1–3 are closed. 1 ran 2026-08-26 (results doc §35). 2 is moot:
the daily state since 2026-08-27 is clamp off with the warmth carried as a CTM (mode `warm`,
results doc §38), so the toggle and its second warm fit were never needed. 3 settled
2026-08-27: stem darkening on with an explicit curve (`fontRendering.stemDarkening.curve` in
the host). Item 4 stands._

1. **Run the Mac→LG comparison.** The only test that separates our software from the monitor's
   limits, and the user's actual acceptance criterion. Check first whether the monitor keeps
   picture mode *per input* — if the Mac's input is not also on Custom, that alone explains a
   difference.
2. **Fit warm multipliers for the clamp-off state, then offer the trade as a toggle.** ON
   (today): ordinary colour exact, wide-gamut flat. OFF: everything at the panel's native
   1.106×, so ordinary content runs ~10 % oversaturated but wide-gamut content stops being
   squashed — and 3.7 % brighter. The mode itself is a runtime file plus a modeset with no
   rebuild, but **flipping it breaks the warmth match** (above), so the toggle needs a second
   warm fit before it is a real choice rather than a regression. This is §13's trade-off and
   it has still never been offered.
3. **Try stem darkening for the text complaint** (above), which is the correct layer and
   costs no fidelity. Needs a rebuild **and a relogin**.
4. **Per-surface colour management**, when niri has it. That turns item 2 from a trade into
   having both. Nothing to do but watch.
5. **Nothing else needs the meter.**
