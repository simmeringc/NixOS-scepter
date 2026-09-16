# 2026-07-05_srgb-clamp-results.md: results, retrospective, and handoff

> **Status: THE PREMISE WAS WRONG — this machine drives this monitor BETTER than the Mac does
> (2026-08-26). Read §35.**
> The one-panel comparison finally ran: same LG, same picture mode, two computers, two runs
> agreeing to 0.13 %. **Mac → LG measures ColorChecker mean ΔE00 2.76 with 15 of 24 patches
> visibly off and white 5081 K. This machine → LG measures 1.00, 0 of 24, white 6609 K.**
> macOS corrects the panel only halfway (1.053× against the native 1.107×) because it builds
> its profile from the EDID, and §14.6 established that this monitor's EDID overstates its
> gamut by 3.3×. The Mac's advantage was always its PANEL, not its colour management.
> The "looks perfect on the Mac" impression was **sharpness** (§34), not colour.
>
> **RESOLVED (§38): THE REFERENCE WAS WRONG.** This project compared against the MacBook
> rendering *sRGB* content (1.027×). The operator looks at it rendering *wide-gamut* content
> (**1.346×**, measured 2026-08-16 and in the record all along). Their reference is 31% more
> saturated than the one we chased, this panel's ceiling is 1.107×, and so **the UNCORRECTED
> panel is the closest this hardware gets** — chosen by eye three times, across two
> compositors. Every accuracy gain moved away from the target. Do not clamp for daily use.
>
> **Superseded — the state before §38:** The warm-layer
> ColorChecker finally ran. The encoded-space multiply is **not** the defect: correcting it
> made every targeted patch worse (2.90 → 3.10 mean against a modelled ideal), so
> `gamma-linear.c` must not ship. The raw warm ΔE00 of 7.58 is a metric artefact — **a perfect
> warm display scores 7.32 on it.** Four mechanisms proposed, four measured away. **Next and
> unrun: the same panel driven by the Mac in its LIVED state (True Tone + Night Shift ON)** —
> the only reference that assumes nothing about our own pipeline.
>
> **Monitor as it actually sits: CUSTOM, SHARPNESS 100.** (_Amended 2026-09-04: VCP 0x87 reads
> 100; 80 was where it sat when this block was written._) The OSD moves sharpness in steps of
> 10, and 80 is where the user settled after finding 100 over-sharp. Every "this machine"
> number below was measured at 100 (`measurements/2026-08-26/lg-dp3-sharp100/`); sharpness
> costs 0.05 of ColorChecker mean across its whole 50→100 range, so 80 sits inside the
> panel's own overnight drift and nothing was re-measured for it. Read §34.
> The Custom Game recalibration of §33 is **abandoned in place** — the thing it chased was a
> single monitor control. Custom Game runs sharpness 100 where Custom runs 50, and **sharpness
> is what "the text is easier to read" was about**; it costs no colour accuracy (ColorChecker
> 1.05 → **1.00**) and is not what collapsed that mode's crosstalk (0.71 at sharpness 100
> against the mode's 0.36). So **Custom + sharpness 100 wins on every axis and ties on the one
> that prompted the switch.** Reverted to the Custom constants; the running build already
> carried them, so no rebuild and no relogin. §34.3 records the generalisable mistake: the
> instrument could not see the quantity being reported.
>
> **Status earlier: RECALIBRATED FOR CUSTOM GAME, awaiting a switch and relogin. Read §33.**
> The monitor moved to the **Custom Game** picture mode — the one the Mac's input has been in
> all along, which makes it the mode the acceptance test was always against. Everything was
> re-derived for it: response curve, matrix, white fold, crosstalk correction. **Predicted
> green 0.0183 → 0.0057.** The mode is measurably harder to correct (only 36 % of the red the
> matrix asks for arrives, against 76 % in Custom) so its best is about half of Custom's
> 0.0026 — a deliberate trade, because it is what the reference uses and what looks right.
> **Brightness and warmth must be re-fitted after the relogin.**
>
> **Status earlier: FINISHED. Brightness and warmth match the Mac exactly; the remaining gap is
> not calibration (2026-08-26). Read `2026-08-26_matching-the-mac.md`, then §29-§31.**
> Lived state measured against the Mac: brightness **−0.01 %**, white **Δu'v' 0.00006**,
> warmth **+0.8 K** — 51x inside a just-noticeable step, and in the config since the switch.
> For sRGB content the panel renders **1.003x sRGB** with primaries within 0.002, which is
> *more* accurate than the MacBook's own screen. **What is left is wide-gamut content**: we
> render P3 at 1.004x where the Mac renders 1.35x, and half that gap is the panel (this LG is
> **1.11x sRGB**) rather than the software (niri 26.04 has **no colour-management protocol**).
> §32: the clamp is **not** a free toggle — flipping it moves white Δu'v' **0.0110** because
> the warm multipliers are fitted clamp-on, so a real toggle needs a second warm fit.
> §31 corrects two things the instrument was hiding: **every black level and therefore every
> contrast ratio in this document is room light**, and the overnight white drift is real but
> **sub-visible** (Δu'v' 0.0012), which makes it the floor rather than a problem.
>
> **Status earlier: CALIBRATION FINISHED. The remaining gap is not calibration. Read §29.**
> For sRGB content the LG is now essentially exact — red **0.0003**, green **0.0018**, blue
> **0.0002** from spec, gamut **1.003× sRGB**, which is *more* accurate than the MacBook's own
> screen (1.03×). The correction is now tighter than the panel holds overnight (0.0019 drift
> in seven hours), so further matrix work buys nothing.
> **What the eye is reacting to is wide-gamut content**: we render P3-tagged content at
> 1.004×, identical to sRGB, where the MacBook renders it at **1.35×**. Half that gap is
> software (niri 26.04 has NO colour-management protocol, so one correction covers every
> pixel) and half is the panel (this LG is a **1.11× sRGB** display, not the P3 its EDID
> claims). **The next move is the Mac→LG comparison (§29.3), which has never been run.**
>
> **Status earlier: DONE. Gamut finished, warm layer re-fitted, ladder re-derived (2026-08-26).
> Read §27 then §28.**
> Gamut: green d_xy **0.0026**, red 0.0004, blue 0.0002, yellow 0.0015, ColorChecker mean
> ΔE00 **0.98** / max **1.33**, and the worst patch is no longer green. §28 then closed the
> three non-gamut items: the warm layer had drifted to **0.0096** from its reference and is
> re-fitted to **0.0006** (G 0.6826 / B 0.4065); the ladder reads uniformly +4.8 % since
> Custom mode, so both brightness presets came down (**warm 21→19, clean 18→16**); and the
> secondaries' 0.002–0.003 residual turns out to be **two bright channels not being
> additive** (~1 % luminance, d_xy 0.003), which no CTM or 1-D LUT can express.
> **Nothing outstanding needs the meter.** A rebuild makes the warm multipliers and the
> presets the defaults; both are already live at runtime.
>
> **Status earlier: DONE AND MEASURED — the gamut correction is finished (2026-08-25). Read §27.**
> The crosstalk correction went live at the second relogin and did what §25 predicted:
> **green d_xy 0.0061 → 0.0026** (predicted 0.0031), **yellow 0.0032 → 0.0015**, ColorChecker
> mean ΔE00 **0.98**, max **1.33** — and the worst patch in the set is no longer green. White
> moved 0.0002, which was a guarantee rather than a prediction. Since 2026-08-23 green has
> gone **0.0163 → 0.0061 → 0.0026**. **Nothing here needs another rebuild.** What is left is
> not gamut: the warm layer has never been re-fitted (§27.3), and the brightness ladder still
> predates Custom mode.
>
> **Status earlier: SWITCHED, AWAITING ONLY THE RELOGIN. Read §26 first, then §24-§25.**
> The crosstalk correction is BUILT and the switch is DONE — `niri.service` points at
> `7vyaa1k8…`, verified in the binary — but the running compositor is still the §24 build.
> **§26 is the resume point: what to check first, and the prediction to hold it to.**
>
> **Status earlier the same day: MEASURED AND WORKING, AND A CROSSTALK CORRECTION IS BUILT
> ON TOP AWAITING A RELOGIN. Read §24 then §25.**
> §24 measured the re-derivation on glass and it works: green d_xy **0.0163 → 0.0061**, red
> **0.0005**, blue **0.0002**, ColorChecker mean ΔE00 1.12 → **1.01**. §25 then measured the
> crosstalk at the levels the clamp actually drives — which the frozen patch codes had been
> getting wrong — and folded the compensation into the matrix by boosting the green column
> and paying for it on each row's diagonal, so **every row sum is held to the LSB and white
> and the grays cannot move**. Predicted green **0.0061 → 0.0031**, nothing else worse.
> **Built, not measured: it needs a switch and a relogin.** The warm layer and the
> brightness ladder are still on the old panel's numbers (§24.3).
>
> **Status earlier: ON, RE-DERIVED, AND MEASURED — THE REMAINING ERROR IS THE PANEL'S
> CROSSTALK (2026-08-25). Read §24.**
> The §23 rebuild went live at the 2026-08-25 relogin and was measured the same evening.
> It works: green **0.0163 → 0.0061** d_xy, red 0.0038 → **0.0005**, blue **0.0002**,
> ColorChecker mean ΔE00 1.12 → **1.01** and max 1.77 → **1.42**, shadow-set worst Δu'v'
> 0.0071 → **0.0033**. The prediction was written down before the reading, and green landed
> **0.0003** from the crosstalk figure against 0.0030 from the linear-panel one — which
> answers §22's open question: **the matrix is finished, and what is left in green is the
> panel's own channel crosstalk, which no 3x3 can express.** The next correction belongs in
> the drive levels, not the CTM. Still untouched: the warm layer is back on at multipliers
> fitted to the *old* panel, and the brightness ladder still predates Custom mode (§24.3).
>
> **Status earlier: THE PANEL WAS IN THE WRONG PICTURE MODE; EVERYTHING REBUILT, AWAITING A
> RELOGIN (2026-08-23). Read §23.**
> Setting the monitor to **Picture Mode = Custom** halved what the panel was discarding of
> the correction (red 0.49 → 0.84 beside full green, blue 0.40 → 0.90) and made what it
> still discards even across the channels, while taking contrast from 732:1 to 973:1. The
> green error did not move, because that fix uncovered a second one hiding behind it: the
> matrix was aimed at primaries measured with an uncorrected meter against a panel in a
> different picture mode. Matrix, white fold and response curve are all re-derived and
> built (green 0.0160 → a predicted 0.0063, and the over-unity green row that clipped
> full-scale green is gone). **It goes live at the next login, and nothing is measured
> yet.** The warm layer and the brightness ladder both need re-fitting — §23.6.
>
> **Status earlier: ON, AND THE REMAINING GREEN ERROR IS THE PANEL'S OWN (2026-08-23). Read §22.**
> The user's report — "still not close, especially the greens" — was right, and chasing it
> found the cause. The clamp desaturates sRGB green by adding a little red and blue;
> **only ~68 % of that light arrives, because a dim channel is worth roughly half as much
> beside a channel at full drive as it is alone** (§22.4). Handing the panel those same
> codes with the clamp *off* reproduces the clamp-on green to **d_xy 0.0003**, so the CTM,
> the LUTs and the KMS pipeline are delivering exactly what they were asked to — the
> missing light is light the panel never made. Prime suspects are an in-panel saturation
> engine or APL-dependent processing, and the first move is the monitor's own OSD, because
> DDC colour writes do not commit here (§17.6). Two smaller things fell out: the matrix was
> aimed with an **uncorrected** meter and red is 0.0088 off its true primary (§22.1), and
> the shipped green row's diagonal is **over unity**, so full-scale green clips.
>
> **Status earlier: ON, AND FINISHED ON GLASS (2026-08-23). Read §21.**
> The measured-response LUTs (§19) went live at the 2026-08-23 reboot and were measured
> the same afternoon, both transfer curves in one sitting on one panel state. They do what
> they were built to do: deep-shadow neutrality goes from a 0.0120 Δu'v' warm drift to a
> flat 0.0007–0.0023, 10 of 11 steps better and none worse, while the 43-patch run is
> unchanged at mean ΔE00 1.12 — which §19.6 predicted and is the point. The lived white
> still matches the Mac to 0.0004. **Nothing in this subsystem needs the meter now.** Two
> optional items are left, both in §21: the warm layer multiplies the *encoded* signal, so
> its tint drifts ~0.012 Δu'v' off the lived white through the midtones down (§21.4), and
> the brightness ladder has drifted 5 % since §18 (§21.5).
>
> **Status earlier: ON, RE-DERIVED FROM MEASUREMENT (2026-08-17). Read §16.**
> The clamp is back on with a matrix rebuilt from the measured primaries instead of
> the EDID ones. It is **35% the strength of what shipped**, and by construction it
> lands every primary on the sRGB spec, taking the LG's green from **ΔE 15.9 to ~0**.
> Green and yellow are the whole visible gap: measured against sRGB the LG is 15.9
> off on green and 18.8 on yellow while the MacBook sits at 2.1 and 3.2, and the
> neutrals agree between the two displays to under ΔE 1.4.
>
> **The panel is the fault, and this is now proven rather than argued (§16.1).** The
> NixOS desktop streamed over Sunshine/Moonlight to the MacBook looks correct while
> the same desktop on the LG does not. One source, two panels, opposite verdicts, so
> the content and the compositor are exonerated and the panel is not.
>
> Two corrections to earlier sections, both live: **the LG's gamma is fine** (§14.6.1's
> "2.05 sag" is a black-floor artifact of the analysis, §16.3), and **the LG-to-Mac
> white gap is Δu'v' 0.0163, not the 0.0109 quoted in §15.3**, which is the distance to
> D65. White is still an OSD fix and is still outstanding: `tools/calibrate-white.py`,
> gains R 48 / G 50 / B 45. Contrast, 733:1 against mini-LED, is the one gap that is
> not fixable and should stop being investigated.
>
> **Status earlier: OFF, AND MEASURED (2026-08-16). Read §14.6 for the finding, then §15
> for the state and the plan.**
> Both displays were captured in one sitting on 2026-08-16, before the MacBook
> ships. The headline: **the LG is 1.10× sRGB, not the ~95% DCI-P3 its EDID
> claims**, which overstates its excess over sRGB by **3.3×**. The §8 matrix was
> derived from those EDID primaries, so it over-corrects by about that much, and
> that is why the clamp "read flat next to the Mac" in §13. The hypothesis §13
> left untested is confirmed, and §7 items 4 and 5 close with it. The MacBook
> measured as a reference display (ColorChecker mean ΔE00 0.73, nothing over
> 1.24, gamma flat at 2.19), so "look like the Mac" reduces to "be correct".
> The largest real difference between the two displays is white point: 7237 K
> against 6331 K — an OSD fix, and a scriptable one now that ddcutil reaches
> this panel over DDC/CI (§15.3 Priority 1).
>
> **Status earlier: OFF, AND RESTARTING WITH AN INSTRUMENT (2026-08-15). Read §13 then §14.**
> The clamp is **disabled** (`srgbClamp.enable = false`, commit ff1f54b, 2026-08-12):
> stock nixpkgs niri, no patch, no revive oneshot, no login blink. It was not turned off
> because it failed — it works, verified at scanout — but one fixed CTM flattens
> wide-gamut-tagged content to sRGB along with the oversaturated UI, while macOS
> color-manages per surface and keeps both (§13). A Calibrite Display Pro HL has since
> been bought, **and the MacBook that has been the reference for this entire effort is
> being sold**, which makes capturing it the time-critical job and clamp validation the
> follow-on (§14). That capture happened on 2026-08-16; §14.6 has the numbers.
>
> **Status earlier: WORKING + MITIGATED (2026-08-08 night) — the §11.3 regression is explained
> and fenced, see §11.4.** Some boots come up "born dead": every color prop stored
> correctly but inert at scanout (clamp, night light, probes all invisible). No runtime
> event kills a live pipeline; the 15:00 boot was born dead too and only noticed hours
> later. VT-switch restore does not re-arm the hardware; a real full modeset does
> (`niri msg output DP-3 off` then `on`). Both §11.3 suspects were cleared live. Fix
> shipped: a login oneshot in the srgb-clamp module cycles each physical output once
> niri's IPC answers, so no boot can stay born-dead. Steady state remains `clamp`.
> ~~**The effort is wrapped (§12).** The one open follow-up is ground-truth validation
> with a Calibrite colorimeter, planned in §12; everything else is maintenance.~~
> (Superseded: §13 turned the clamp off, §14 restarts with the meter bought.)
>
> **Status earlier (2026-08-08 evening): REGRESSED — scanout-dead boot, pickup procedure
> in §11.3.** The 15:00 boot stores every color prop correctly (contents verified
> byte-exact by blob decode) but the hardware applies none of them: clamp, night
> light, and even a ctm-swap probe are all invisible. Same generation, kernel, and
> driver as the working 03:06 boot, so the trigger ~~is a runtime event~~ (§11.4: it
> was not; the boot was born dead).
>
> **Status earlier that day: WORKING (2026-08-08).** The v2 clamp is live and verified: the §11.1 probe
> session passed (CTM, CRTC DEGAMMA, and the GAMMA_LUT composition all reach scanout), the
> off/clamp A/B shows a clear desktop-wide desaturation, and the steady state is `clamp`
> mode. The July clobber theory was REFUTED live (REGAMMA has priority over GAMMA_LUT, see
> §11.2); REGAMMA stays abandoned for the reverse reason (while set it silently kills the
> night light).
> Sections 1-10 below are the July retrospective, kept as-is for the record.
>
> **Status as of 2026-07-05 was: PARKED.** The clamp was built through Phase 2 (linear-light gamut
> matrix), verified live and byte-exact in hardware, but the visible result is unsatisfying
> and the implementation is brittle. We have **disabled it and reset the desktop to stock
> niri colors** (and reverted the Ghostty app-level clamp) to get a clean baseline. All the
> implementation stays in-tree and in git history, dormant behind an enable flag, ready to
> resume with a stronger model.
>
> This doc is the handoff. It is the *results/retrospective* companion to the original
> design doc [`2026-06-22_srgb-clamp-design.md`](./2026-06-22_srgb-clamp-design.md)
> (which has the full theory, panel measurements, and the three candidate tracks). Read that
> first for the "why"; read this for "what we actually did, what happened, and where to pick
> up."
>
> Host: `nixos` (RTX 5080 Blackwell, open modules, driver 595.80; niri 26.04 + Noctalia;
> LG "HDR 4K" ~95% DCI-P3 wide-gamut panel, on DP-3, CRTC obj 62, card1 this boot).

---

## 1. TL;DR of where this landed

- The **diagnosis is correct and proven**: the panel is wide-gamut (~95% DCI-P3), niri does
  no color management, so sRGB content is physically oversaturated. A 3×3 gamut matrix
  applied **in linear light** is the right fix, and this exact machine's KMS pipeline
  supports it.
- The **plumbing works end to end**. We patched niri to program the CRTC `CTM`, plus
  `DEGAMMA_LUT` (sRGB decode) before it and `NV_CRTC_REGAMMA_LUT` (sRGB re-encode) after it.
  On the running system all three blobs are live and non-identity on the active CRTC, and the
  journal confirms all three stages applied on each login.
- The **visible result is disappointing**. Phase 1 (matrix in gamma space) removed only
  ~10% of the oversaturation. Phase 2 (matrix in linear light) is mathematically on-target
  but, in practice, the perceived change is small and hard to distinguish from "nothing
  changed," and we could not conclusively validate it visually (no sRGB reference mode on
  this LG, and the only on-screen A/B was the double-corrected Ghostty).
- The **implementation is brittle**: it depends on a hand-maintained source patch against
  niri's private `tty.rs`, on out-of-band DRM writes that bypass atomic KMS, on an
  undocumented NVIDIA-specific property (`NV_CRTC_REGAMMA_*`) whose transfer-function
  semantics we never nailed down, and on CRTC/card numbers that drift across boots.
- **Decision:** park it. Reset to stock so daily use isn't riding on a fragile,
  marginal-benefit patch. Resume later with fresh eyes / a stronger model.

---

## 2. What we built (chronological)

The track chosen was **§6 "patch niri to set the CTM"** from the design doc: niri holds the
DRM master, so the clamp has to come from inside niri. The patch adds property-wrapper
structs that mirror niri's existing `GammaProps`, and programs the color pipeline at surface
build (re-applying on VT-switch/session resume).

### Phase 0 — probe (PASSED, 2026-07-05)

A deliberate R↔B swap test matrix was shipped as the CTM. It produced a visible screen-wide
red/blue swap, proving **NVIDIA driver 595 honors a legacy-set (non-atomic) CRTC CTM**. This
retired the biggest risk from the design doc ("no wide-gamut clamp is empirically confirmed
on driver 595 on any compositor") and meant the atomic-commit fallback was not needed.

### Phase 1 — real matrix in gamma space (shipped, then found ~90% ineffective)

Commit `e6836ed`. Replaced the probe matrix with the real §8 sRGB→panel gamut matrix
(row-major S31.32 sign-magnitude, 9 hex words; row sums = 1.0 so grays are unchanged; entry
[2] carries the sign bit). Verified live and **byte-exact**: the CTM blob on the active CRTC
decoded to the §8 matrix exactly.

**But it barely worked.** Applying a gamut matrix to sRGB-**encoded** values removes only
~10-13% of the oversaturation error on this panel (measured this session from the panel +
sRGB primaries: green ~13%, red ~10%, cyan ~0%). The desaturation lives in the cross-channel
terms, and the sRGB encoding crushes those ~8-12×. So the earlier note calling Phase 1
"visually correct, slightly off" was **wrong**: gamma-space gamut mapping is almost entirely
ineffective. This is the key lesson and the reason Phase 2 was mandatory, not optional.

### Phase 2 — matrix in linear light (built, activated, live)

Commit `3c449a2` (+ `5605e34` docs). Wrap the CTM in sRGB decode/encode 1-D LUTs so the
matrix acts in linear light:

```
DEGAMMA_LUT (sRGB EOTF, encode→linear)  →  CTM (gamut matrix)  →  NV_CRTC_REGAMMA_LUT (sRGB OETF, linear→encode)
```

The re-encode deliberately goes in NVIDIA's `NV_CRTC_REGAMMA_LUT` (a separate CRTC prop,
otherwise unused) rather than `GAMMA_LUT`, so the 3100K night light (Noctalia → wlsunset,
which writes `GAMMA_LUT` continuously) keeps that property to itself and the two features
don't fight. The patch adds a generic `LutProps` struct (mirrors `GammaProps`/`CtmProps`) and
builds each LUT at the property's advertised size from `srgb_decode`/`srgb_encode`.

Mathematically Phase 2 lands on target (per-channel error → ~0.000). It builds (exit 0),
activates via `nixos-rebuild switch`, and takes effect on the next **log out / in** (the
pipeline is programmed at surface build; activation does not restart niri).

---

## 3. Live verification (what we actually confirmed on hardware, 2026-07-05)

All of this was hard-checked on the running system, post-reboot, with Phase 2 active:

- **Running binary is the patched niri.** It emits the patch's DEBUG lines that stock niri
  does not have.
- **Journal, every login:** `applied sRGB-clamp CTM (gamut matrix)`,
  `applied sRGB-clamp DEGAMMA (Phase 2 sRGB decode)`,
  `applied sRGB-clamp REGAMMA (Phase 2 sRGB re-encode)`.
- **Live CRTC (obj 62, DP-3, card1)** via `drm_info`: `CTM`, `DEGAMMA_LUT`, and
  `NV_CRTC_REGAMMA_LUT` are all present and **non-identity** (distinct non-zero blob IDs),
  with `GAMMA_LUT` a separate non-zero blob (the night light) — confirming the two pipelines
  coexist as designed.
- **REGAMMA is honored under `NV_CRTC_REGAMMA_TF = Default`**: the screen did *not* come up
  too dark, which was our predicted failure signature if `Default` ignored the LUT (in which
  case `TF = Linear` would have been needed). So `Default` = LUT-applied, at least for the
  darkness test.
- **Out-of-band DRM writes reach scanout on 595**: separately proven by live-flipping the
  night-light `GAMMA_LUT` to an extreme 1000K deep-orange ramp via `wlsunset` and watching
  the panel go orange.

So the pipeline is, as far as we can measure, correct and complete. The problem is not that
it doesn't run.

---

## 4. Why the results are unsatisfying / brittle (honest assessment)

This is the reason for parking. Two separate problems:

**A. The visible payoff is marginal and unverifiable.**
- Even correct, the matrix only compresses **saturated** colors and leaves neutrals/grays
  untouched (row sums = 1.0). A mostly-neutral desktop UI barely moves, so the result reads
  as "did anything happen?"
- We had **no clean on-screen A/B**. This LG has **no sRGB Picture Mode** in its OSD, so we
  couldn't validate against a hardware sRGB reference. The one on-screen reference was
  Ghostty — which had the same matrix baked at the app level, so under desktop-wide Phase 2
  it was **double-corrected** (over-desaturated), making it a misleading comparison, not a
  control.
- We never produced a measured before/after of on-screen color (e.g. a colorimeter or even a
  screenshot-through-a-known-pipeline), so "it's mathematically 0.000 error" is a claim about
  the matrix, not a measurement of the panel output.

**B. The implementation is fragile.**
- **Hand-maintained patch against niri internals.** `niri-srgb-clamp.patch` edits private
  `src/backend/tty.rs`; any niri version bump can break the hunks. Regenerating it is a
  manual dance (build `nixpkgs#niri.src`, git-init a copy, re-apply, re-diff).
- **Out-of-band, non-atomic DRM writes.** The patch sets properties directly, outside niri's
  atomic commit path. It happens to work on 595, but it's exactly the kind of thing a driver
  update can stop honoring.
- **Undocumented NVIDIA property.** `NV_CRTC_REGAMMA_*` is NVIDIA-specific and undocumented;
  we left `TF` at `Default` on an assumption. We never confirmed the exact pipeline order
  (is REGAMMA really after CTM? where does GAMMA_LUT sit relative to it?) or the precise
  `Default` vs `Linear` semantics beyond the coarse "screen isn't dark" test.
- **Drifting identifiers.** Card number (card1 vs card2) and connector (`DP-3`) drift across
  boots/driver reloads; any tooling that hard-codes them breaks.
- **Only correct because of a coincidence of white points.** Grays survive only because sRGB
  and the panel share D65; if that assumption ever changes the neutral axis tints.

None of these is fatal, but together they make it a bad thing to depend on daily for a payoff
you can barely see.

---

## 5. The parking decision — what we reverted (2026-07-05)

Goal: get back to exactly what a fresh niri install + stock Ghostty would show, while keeping
every line of the work recoverable.

1. **Disabled the niri clamp.** `my.desktop.niri.srgbClamp.enable = false` in
   `modules/hosts/nixos-scepter.nix`. This drops the overlay, so the next build uses **stock nixpkgs
   niri** (unpatched). Takes visible effect on the next **log out / in**.
2. **Reverted the Ghostty app-level clamp.** Restored the stock Afterglow palette in
   `modules/features/dev/shell/ghostty.nix` (the pre-clamp hex was preserved in trailing
   `# was #...` comments and is what we restored). Ghostty is now stock, single-corrected =
   uncorrected, same as every other app.
3. **Left the implementation in place.** `niri-srgb-clamp.nix` and `niri-srgb-clamp.patch`
   stay in the tree, just gated off. The module's header documents the phases and rollback.

**What did NOT change:** the night light (Noctalia → wlsunset → `GAMMA_LUT`) is independent
of the clamp and keeps working. Everything the clamp touched (`CTM`/`DEGAMMA`/`REGAMMA`) is
simply no longer programmed once you re-login on stock niri.

---

## 6. How to resume

To turn the whole thing back on exactly as it was:

1. `my.desktop.niri.srgbClamp.enable = true;` in `modules/hosts/nixos-scepter.nix`.
2. `nixos-rebuild switch` (rebuilds patched niri from source, a few minutes).
3. **Log out / in** (the pipeline is programmed at surface build, not on activation).
4. Optionally re-apply the Ghostty app-level matrix from git history (commit `3c449a2` era) —
   but note that with the desktop-wide clamp on, the app-level bake is redundant and
   double-corrects; leave it off unless deliberately testing app-level vs compositor-wide.

The full patch is recoverable from git even if the file were deleted: it is committed at
`3c449a2` (Phase 2) with `e6836ed` (Phase 1) and `5605e34` (docs) as context.

---

## 7. Open questions for a stronger model (the real to-do list)

In rough priority order:

1. **Get a ground-truth measurement.** The single biggest gap. Without a colorimeter reading
   (or at least a trustworthy screen-capture-through-known-transform), we're flying blind on
   whether Phase 2 output actually matches sRGB on the panel. Everything else is secondary to
   this. Consider: a hardware colorimeter (DisplayCAL / ArgyllCMS), or borrowing the MacBook's
   color-managed rendering of a known target as a visual reference.
   *(2026-08-08: chosen route = Calibrite colorimeter, plan in §12.)*
2. **Nail the NVIDIA REGAMMA semantics.** Confirm the real pipeline order on 595
   (`DEGAMMA → CTM → REGAMMA → GAMMA_LUT`?), and whether `NV_CRTC_REGAMMA_TF` should be
   `Default` vs `Linear` vs an explicit LUT. This is the least-understood part and the most
   likely source of a subtle wrongness. NVIDIA's open-gpu-kernel-modules headers / the
   `NV_CRTC_*` KMS property definitions are the place to dig.
3. **Consider a less brittle delivery than an out-of-band patch.** Options: (a) upstream a
   real color-management feature / properly plumbed CTM into niri via atomic KMS; (b)
   re-evaluate **Hyprland** (design doc Track 3: native `cm = srgb` + per-monitor ICC, our
   NVIDIA setup is its blessed path) now that we've paid the learning cost and confirmed the
   panel/driver behavior; (c) the monitor-OSD sRGB mode if a firmware/panel with one is ever
   available (this LG has none).
4. **Verify the §8 matrix itself.** It was derived from EDID-reported primaries
   (R 0.680/0.315, G 0.280/0.674, B 0.152/0.050, white D65). EDID primaries are often
   approximate; a measured panel profile could change the matrix materially and might explain
   the underwhelming look.
5. **Re-derive whether "barely visible" is expected or a bug.** Quantify the expected
   perceptual delta for this specific panel's gamut vs sRGB (e.g. ΔE of fully-saturated
   primaries before/after). If the true expected change really is small, then the effort is
   miscalibrated and OSD/Hyprland/accepting-it become more attractive. If it should be
   obvious and isn't, something in the pipeline is still wrong.

---

## 8. Diagnostic tooling / recipes that worked

- **Inspect KMS props** (no drm_info/modetest installed): `nix run nixpkgs#drm_info -- /dev/dri/card1`
  (card number drifts; NVIDIA has been card1 and card2 across boots — check both). Look at
  the **connected** connector's CRTC for `CTM` / `DEGAMMA_LUT` / `NV_CRTC_REGAMMA_LUT` /
  `GAMMA_LUT` blob IDs (0 = unset/identity) and `NV_CRTC_REGAMMA_TF`.
- **Decode a CRTC blob** (CTM/GAMMA_LUT/DEGAMMA to bytes): a tiny Python calling
  `DRM_IOCTL_MODE_GETPROPBLOB` (`0xC01064AC`) on `/dev/dri/cardN`. Reading blobs needs **no**
  DRM master.
- **Confirm patched niri is running:** `journalctl -b 0 | grep -i srgb-clamp` — the three
  `applied sRGB-clamp …` DEBUG lines only exist in the patched binary.
- **Live gamma-flip test** (proves out-of-band writes reach scanout): `pkill -x wlsunset`
  then run your own `wlsunset -t <K> -T <K+> -S 23:59 -s 00:00 -d 1`. Noctalia aggressively
  respawns its own 3100K instance and steals the wlr-gamma-control lock, so kill competitors
  during the grab window. Restore by killing all wlsunset and letting Noctalia respawn one
  (verify `GAMMA_LUT` blob ≠ 0 afterward).
- **Regenerate the patch** after a niri bump: `nix build nixpkgs#niri.src` → copy to /tmp →
  `git init` + apply old patch → edit `src/backend/tty.rs` → `git diff <baseline>` → patch file.
  Keep edits line-count-neutral where possible so hunks stay valid.
- **Build the patched niri without switching:**
  `nix build .#nixosConfigurations.nixos-scepter.config.programs.niri.package`.

---

## 9. File map

| File | Role |
|------|------|
| `modules/features/desktop/niri/srgb-clamp/niri-srgb-clamp.nix` | Module: `my.desktop.niri.srgbClamp.enable` + overlay that patches the `niri` attribute. Header documents phases + rollback. **ON as of 2026-08-17 (§16.4).** (Foldered into `srgb-clamp/` beside its patch.) |
| `modules/features/desktop/niri/srgb-clamp/niri-srgb-clamp.patch` | The source patch to niri 26.04 `src/backend/tty.rs`: `CtmProps` + `LutProps`, programs DEGAMMA → CTM → REGAMMA at surface build, re-applies on VT-switch. **Carries the measured-primary matrix since 2026-08-17; the §10 constants are superseded (§16.4).** |
| `modules/hosts/nixos-scepter.nix` | Host flip. **Set to `true`** as of 2026-08-17. |
| `modules/features/dev/shell/ghostty.nix` | Previously baked the same matrix into Ghostty's palette (app-level proof). **Reverted to stock Afterglow** and not revisited: the compositor-level clamp covers every surface, so the app-level copy has no reason to come back. |
| `subsystems/color-management/2026-06-22_srgb-clamp-design.md` | Original design/decision doc: theory, panel measurements, the three tracks, §8 matrix derivation. **Its primaries are EDID-derived and wrong by 3.3× (§14.6.2); read it as history, not as constants.** |
| `subsystems/color-management/2026-07-05_srgb-clamp-results.md` | This doc: results, retrospective, parking decision, resume instructions, and the 2026-08-16 measurements + 2026-08-17 fix (§14–§16). |
| `subsystems/color-management/measurements/` | Raw instrument output, one directory per session, with the conditions in each `NOTES.md`. Committed: once the MacBook ships its numbers exist nowhere else. |
| `subsystems/color-management/tools/` | Capture and calibration tooling. `run-lg-session.py` (full LG capture, one command), `measure-paced.py` (hand-driven, for the Mac), `calibrate-white.py` (closed-loop DDC white point, §16.5), `analyze.py`, `meter.py`, the patch pages. |
| `subsystems/color-management/2026-08-16_capture-runbook.md` | How to run a measurement session end to end. |

---

## 10. Appendix — key constants

> **Superseded 2026-08-17. The primaries and the matrix below are wrong and are kept only
> as the record of what shipped.** EDID overstates this panel's gamut by 3.3× (§14.6.2);
> the matrix built on it over-corrects by roughly that much, which is why the clamp read
> flat. **Use §16.4 for the live constants and §14.6.2 for the measured primaries.**

- **Panel EDID primaries (as reported, NOT measured):** R 0.680/0.315, G 0.280/0.674,
  B 0.152/0.050, white D65. Claimed ~95% DCI-P3 ("LG HDR 4K", 27UP850 / 32UN880 class).
  **Measured 2026-08-16: R 0.6494/0.3409, G 0.3027/0.6364, B 0.1492/0.0592 — 1.10× sRGB,
  not 1.32×.**
- **§8 sRGB→panel gamut matrix (CTM), SUPERSEDED**, row-major S31.32 sign-magnitude, 9 u64
  hex words as shipped 2026-07-05 through 2026-08-12 (entry [2] has sign bit 63 set; row
  sums = 1.0 ⇒ grays unchanged):
  ```
  0xe1d5c98a, 0x2221fc6f, 0x8000000003f7c5f9,
  0x0998e8e9, 0xf0c7d810, 0x059f3f07,
  0x0397e7a4, 0x11d38686, 0xea9491d6
  ```
- **Effectiveness of gamma-space (Phase 1) application** on this panel: green ~13%, red ~10%,
  cyan ~0% of the oversaturation error removed — i.e. ~90% ineffective. This is *why* linear
  light (Phase 2) is required.
- **Pipeline:** `DEGAMMA_LUT` (sRGB EOTF, decode) → `CTM` (gamut) → `NV_CRTC_REGAMMA_LUT`
  (sRGB OETF, encode). Night light stays on `GAMMA_LUT` (independent).

---

## 11. Resumption (2026-08-07): root cause found, pipeline reworked

Re-read with fresh eyes plus a source dive into NVIDIA's open-gpu-kernel-modules
(595.58.03: `nvkms-evo.c`, `nvkms-evo3.c`, `nvidia-drm-crtc.c`), this session established:

**Root cause of "Phase 2 looked inert": `NV_CRTC_REGAMMA_LUT` and `GAMMA_LUT` feed the SAME
hardware OLUT.** There is one output LUT per head. The standard `GAMMA_LUT` reaches it via
the legacy path, `NV_CRTC_REGAMMA_LUT` via a separate "override" path, and
`nvEvoSetLUTContextDma()` overwrites the OLUT with the legacy surface whenever legacy LUT
state changes: last writer wins, nothing composes them. The Noctalia night light (wlsunset,
forced 3100K, always on) writes `GAMMA_LUT` right after login, so our sRGB re-encode was
silently discarded seconds after niri applied it. Crucially, the CRTC **property read-back
still shows our blob**, which is exactly why §3's `drm_info` "verification" passed: a set
blob proves the driver stored it, not that hardware scans it out.

**The §3 logic hole.** "Screen not dark under TF=Default" only ruled out (DEGAMMA live +
re-encode missing). It is equally consistent with BOTH 1-D LUT stages being inert at
scanout, which degrades the pipeline to exactly Phase 1 (gamma-space CTM, ~10% effect,
"looks unchanged") — matching every July observation. Whether the CRTC `DEGAMMA_LUT`
reaches scanout on Blackwell/595 has, additionally, essentially no real-world consumers
(KWin/Mutter do color in shaders), so it remains empirically open. NVIDIA's own vendor
degamma properties are per-plane (`NV_PLANE_DEGAMMA_*` program the window ILUT), which is
the contingency slot if the CRTC path proves dead.

**The rework (patch v2, committed with this doc update):**

- **Runtime mode file** `~/.config/niri/srgb-clamp-mode`, read on every apply (surface
  build and session resume; a VT switch triggers resume and CRTC props reset across it).
  Test loop: write mode, VT-switch away/back, look. No rebuild, no relogin. Missing file =
  `clamp`.
- **Probe modes**, each programming ONLY its stage with an unmissable value and clearing
  the rest: `ctm-swap` (R↔B), `degamma-invert`, `regamma-invert` (night light must be
  quiesced), `plane-degamma-invert`. An unchanged screen = that stage does not reach
  scanout. This is the §7.1 "extreme-value test" the CTM got in Phase 0, now for every
  stage.
- **The fixed pipeline (`clamp` mode):** `DEGAMMA_LUT` (sRGB decode) → `CTM` (§8 matrix) →
  `GAMMA_LUT` carrying the sRGB OETF **composed with the client ramp** inside
  `GammaProps::set_gamma` (`lut[i] = ramp[OETF(i/(N-1))]`, linear interpolation; plain OETF
  when no client ramp). `NV_CRTC_REGAMMA_LUT` is abandoned: `GAMMA_LUT` gets exactly one
  writer, and the night light keeps working because its ramp is composed on top of the
  re-encode. `clamp-plane` is the same with the decode in `NV_PLANE_DEGAMMA_LUT`
  (contingency for a dead CRTC DEGAMMA).
- Journal: `journalctl -b 0 | grep srgb-clamp` shows the applied mode and per-stage
  results on every login/resume.

**Failure signatures in `clamp` mode** (what a wrong screen means, so a bad result is
diagnostic instead of confusing):

| Screen looks | Meaning | Next step |
|---|---|---|
| correctly desaturated (like old clamped Ghostty) | full pipeline live | done; run the A/B |
| unchanged (still oversaturated) | DEGAMMA and GAMMA-OETF both inert (or mode not applied; check journal) | probes 2-5 |
| washed out / too bright | GAMMA-OETF live but DEGAMMA dead (encode applied to already-encoded values) | `clamp-plane` |
| too dark | DEGAMMA live but the GAMMA_LUT re-encode missing (composition failed or OLUT cleared; check journal) | inspect `srgb-clamp` journal lines |

**Probe results (2026-08-08): session complete, all verdicts below.**

| Probe | Expected if live | Observed | Verdict |
|---|---|---|---|
| `ctm-swap` | R/B swapped desktop | R/B swapped (2026-08-08) | PASS: CTM live at scanout |
| `degamma-invert` | negative image | negative image (2026-08-08) | PASS: CRTC DEGAMMA live at scanout |
| `regamma-invert` (night light off) | negative image | negative image (2026-08-08) | PASS: REGAMMA override live at scanout |
| `regamma-invert` + night light back on | negative vanishes (clobber live) | negative persisted across a clean wlsunset restart (no VT hop; read-back: REGAMMA blob 152 and GAMMA_LUT blob 154 both set, invert scans out) | REFUTED: REGAMMA has priority over GAMMA_LUT while set, not last-writer-wins |
| `plane-degamma-invert` | negative image | not run | skipped: CRTC DEGAMMA passed, contingency unneeded |

**Probe-session findings (2026-08-08).** The clobber story from the §11 source dive is wrong
in direction: with both properties holding blobs, hardware scans out the
`NV_CRTC_REGAMMA_LUT` override and ignores `GAMMA_LUT` (verified live: killing and
restarting wlsunset produced two fresh GAMMA_LUT writes while `regamma-invert` was set,
and the screen stayed negative with no re-apply in the journal; a first attempt at this
observation was contaminated by a VT hop at 03:17:26 that re-asserted the invert after
wlsunset's write). Two consequences:

- The v2 design conclusion stands, for the reverse reason: `GAMMA_LUT` must be the single
  OLUT writer not because night light would clobber a REGAMMA re-encode, but because a set
  REGAMMA would silently kill night light (its GAMMA_LUT writes never reach scanout).
- The July "Phase 2 looked inert" observation is REOPENED: night-light clobber cannot
  explain it (REGAMMA would have won). Since the warm tint was never reported missing in
  July, the likely story is that v1 never got its REGAMMA blob live at all (wrong
  format/CRTC/ordering, or the set silently failed). Archaeology only; nothing in v2
  depends on it.

### §11.1 Handoff: exact state + the probe procedure (written 2026-08-08, pre-reboot)

**State right now:** patch v2 committed (`1ea296c`, docs `d7cbb79`), generation switched, so
the NEXT login (or reboot) runs the patched niri. `~/.config/niri/srgb-clamp-mode` contains
`off`, so the desktop starts stock-looking. Nothing else is pending; the probe session below
is the next action. A fresh Claude session should read §11 + this section and pick up here.

**The loop for every test:** write the mode, then VT-hop (Ctrl+Alt+F2 away, Ctrl+Alt+F1
back; the session is on tty1). The VT hop makes niri re-read the mode file and re-program
everything. No rebuild, no relogin. Panic button at any time:
`echo off > ~/.config/niri/srgb-clamp-mode` + VT hop = stock colors.

1. **After first login:** `journalctl -b 0 | grep srgb-clamp` should show
   `applying mode Off` plus per-stage "cleared" lines, and which properties were found
   (CTM, DEGAMMA, REGAMMA, plane DEGAMMA + the primary plane handle).
2. `echo ctm-swap > ~/.config/niri/srgb-clamp-mode` + VT hop. Expect red/blue swapped
   (sanity; this probe passed in July).
3. `echo degamma-invert > ~/.config/niri/srgb-clamp-mode` + VT hop. Negative image =
   CRTC DEGAMMA reaches scanout. Unchanged = the July suspect confirmed dead.
4. Night light OFF in Noctalia, then `echo regamma-invert > ...` + VT hop. Negative =
   REGAMMA override live while GAMMA_LUT is quiet. Then night light back ON: negative
   vanishing = the OLUT clobber watched live (July root cause confirmed).
5. Only if (3) was unchanged: `echo plane-degamma-invert > ...` + VT hop.
6. Finale: `echo clamp > ...` + VT hop. Read the result against the failure-signature
   table above (correct look / unchanged / washed-out => clamp-plane / dark).

**Afterwards:** fill in the probe table above, then run the A/B (Chrome
`--force-color-profile=display-p3` vs plain, plus the TradingView chart), decide
clamp vs clamp-plane as the steady state, and update this doc + the module header +
the memory file with the outcome. If NEITHER degamma probe shows anything, stop:
the KMS route is dead on this driver and the decision is shader-clamp patch vs
kernel 6.19 + driver 610 colorops (see the research summary in git history / §7).

**Verification plan for the final clamp** (the clean A/B §4 lacked): Chrome launched with
`--force-color-profile=display-p3` renders sRGB content correctly for this ~P3 panel at
the app level. With clamp `off`, P3-Chrome next to plain Chrome shows the reference vs the
oversaturated rendering; with clamp on, plain apps should match the reference (and
P3-Chrome goes double-corrected, expected). Anchor: the desktop should look like the old
palette-baked Ghostty did.

### §11.2 Outcome (2026-08-08): clamp verified live, steady state = clamp

The probe session ran start to finish; verdicts are in the §11 table and findings block.
The finale and A/B:

- `clamp` mode applied cleanly. Journal: `CTM set` / `DEGAMMA Decode` / `REGAMMA Clear`;
  read-back on the active CRTC: DEGAMMA_LUT blob 162, CTM blob 154, composed GAMMA_LUT
  blob 146, REGAMMA 0.
- off/clamp toggle against saturated test content (`/tmp/srgb-test.html`: sRGB primaries,
  TradingView green/red, skin tones, neutral gray): switching to `off` visibly punches up
  the entire desktop; switching back desaturates it. The pipeline is live at scanout, not
  just in read-back (the §3 lesson).
- Night-light composition works: with wlsunset running under clamp the desktop rendered
  normal-warm (OETF composed with the client ramp in `set_gamma`), and disabling night
  light recomposed to the plain OETF with the clamp intact.
- The planned Chrome reference was a dud: `--force-color-profile=display-p3` rendered
  identically to plain Chrome under Wayland/ozone (flag apparently ignored there). Do not
  reach for it again; correctness rests on the off/clamp A/B plus the §4 anchors (old
  palette-baked Ghostty, TradingView). Optional future check: compare the test page
  against a color-managed phone display.
- Decision: **steady state = `clamp`** (CRTC route). The `clamp-plane` contingency is not
  needed (CRTC DEGAMMA is live). Mode file left containing `clamp`; a missing file also
  means clamp.
- Open archaeology, does not affect v2: why July's Phase 2 REGAMMA looked inert. The
  clobber explanation is dead (§11 findings), and the warm tint was never reported missing
  in July, so the likely suspect is that v1's REGAMMA write never got live in the first
  place.

### §11.3 Regression (2026-08-08 evening): scanout-dead boot, bisect pending

Hours after §11.2, the machine rebooted (15:00:41) and the clamp went visually dead.
Caught via a Mac-vs-NixOS side-by-side: the desktop rendered teal (this panel's native
green primary 0.280/0.674 is cyan-shifted vs sRGB green, so *uncorrected* green reads
teal) and showed no night-light warmth despite `wlsunset -t 3100` running.

**Evidence chain, all verified live on the broken boot:**

- Patched niri running (PID 2515 since 15:01:06); journal shows the user's off/clamp
  toggles at 17:46–17:47 applying cleanly (`applying mode Off` / `Clamp`, `CTM set`,
  `DEGAMMA Decode`, `REGAMMA Clear`).
- Card drift this boot: NVIDIA = **card3** (DP-3 → CRTC obj **62**, ACTIVE, 4K@60);
  card1 = vkms parking output (niri-desktops feature); card2 = AMD iGPU; card0 =
  simple-framebuffer. The journal's `missing CTM property` spam is the clamp probing
  the vkms surface — harmless.
- Blob decode on CRTC 62 (GETPROPBLOB `0xC01064AC`, no master needed): CTM blob 159 =
  the §8 matrix **byte-exact**; DEGAMMA 161 = clean sRGB decode; GAMMA 157 = sRGB OETF
  composed with the 3100K ramp (B/R endpoint 0.412). Software layer 100% correct.
- Screen shows none of it, and **`ctm-swap` produced NO red/blue swap.** Hardware is
  ignoring legacy-set CRTC color props wholesale. Read-back lies (the §3 lesson, third
  time now).
- **Both boots ran the identical generation** (`08h08m42s`, label timestamps are UTC =
  02:08 local; same `init=` cmdline, kernel 6.18.35, driver 595.80). The 03:06 boot
  passed every probe visibly; the 15:00 boot is deaf. So: not an update — a runtime
  event this boot.

**Suspects (in order):**

1. The 15:44 `nixos-rebuild switch` churn: `vkms-late` was stopped and restarted,
   ripping the vkms DRM device out from under live niri and reinserting it
   (Noctalia/swaybg restarted at the same moment).
2. LG DP input hot-swapping to the Mac and back during the comparison session (DP
   re-link; the patch re-applies only at surface build and VT resume — there is no
   hotplug/connector-change re-apply hook).

**State at reboot:** `~/.config/niri/srgb-clamp-mode` deliberately contains
**`ctm-swap`**, so the next login self-reports.

**Pickup procedure (next session, after reboot):**

1. Log in. **Desktop red/blue-swapped?** → clean-boot scanout works; the install is
   fine. `echo clamp > ~/.config/niri/srgb-clamp-mode` + VT hop to restore, confirm
   the desaturation and warmth are back, then bisect:
   a. Switch the LG input to the Mac and back, VT hop, check the clamp is still
      visible. If dead → hotplug is the killer; fix = re-apply CTM/LUTs on connector
      change events in the patch.
   b. `sudo systemctl restart vkms-late`, VT hop, check again. If dead → the vkms
      device churn is the killer; fix = guard vkms-late against restart-on-switch
      (`restartIfChanged = false` or equivalent) and/or the same hotplug re-apply.
2. **Desktop normal (no swap)?** → clean boot is also dead now; runtime-event theory
   weakens. Next: full monitor power-cycle (mains, not standby), re-probe; check
   `journalctl -b 0 | grep srgb-clamp` for apply errors; compare boot journals
   against the working 03:06 boot (`journalctl -b -N`); consider driver-state
   corruption that survives warm reboots (cold boot).
3. Quick tells for any future boot: cold-looking screen while wlsunset runs at 3100K
   = props dead (clamp and night light share the pipeline and die together).
   Blob-decode recipe: python via `DRM_IOCTL_MODE_GETPROPBLOB` on `/dev/dri/cardN`
   (find NVIDIA card via `/dev/dri/by-path/*01:00.0-card`), CRTC props from
   `nix run nixpkgs#drm_info`.

### §11.4 Resolution (2026-08-08 night): boots are born dead; a full modeset revives them

The §11.3 pickup ran after the next reboot (18:06 boot, NVIDIA = card2 this time). The
`ctm-swap` self-report never fired: the mode file had been flipped back to `clamp` at
17:59, pre-reboot. What the session established, each step verified live:

- **The 18:06 boot came up born dead.** Clamp applied cleanly at login (journal 18:06:28:
  `CTM set` / `DEGAMMA Decode` / `REGAMMA Clear`; CRTC 62 read-back: CTM 150, DEGAMMA 151,
  composed GAMMA_LUT 158, REGAMMA 0) and the screen showed none of it — the user reported
  the same dead look as pre-reboot, no night-light warmth despite wlsunset at 3100K.
- **A real full modeset re-arms scanout.** `echo ctm-swap > mode` + `niri msg output DP-3
  off` / `on` (the off/on rebuilds the surface, which re-reads the mode file and forces a
  full modeset with link retrain) produced the unmissable R/B swap. Same cycle with
  `clamp` restored the muted-and-warm desktop. This is the revival trick and the panic
  button for any future dead screen.
- **VT-switch restore does NOT re-arm.** On the 15:00 boot the 17:46 off/clamp toggles
  were VT-hop driven (journal: `pausing session` / `resuming session`) and stayed
  invisible. VT restore reprograms props but skips the full modeset; a deaf pipeline
  stays deaf.
- **The "runtime event" theory is dead; the 15:00 boot was born dead too.** Clamp applied
  at 15:01:06 login into an already-deaf pipeline; nobody looked closely until the 17:46
  Mac comparison. Nothing needed to kill it mid-session.
- **Both §11.3 suspects cleared live.** (a) LG input hot-swap to the Mac and back: clamp
  survived, still muted and warm. (b) The vkms churn mechanism is impossible as written:
  `vkms-late` has no `ExecStop`, so stop/restart never unloads the module (and niri holds
  a refcount that would block rmmod); a restart is a no-op `modprobe`.
- **No visible cause.** Monitor was on the NixOS input throughout both dead boots (user
  confirmed). Zero nvidia-modeset/nvkms kernel messages on any boot; the login journals
  of born-alive (03:06) and born-dead (15:00, 18:06) boots are line-for-line equivalent.
  Whatever decides armed vs dead is a boot-time race inside the driver/hardware, invisible
  to software. Detection is impossible from the inside: read-back lies (lesson learned a
  third and fourth time now).
- **Fix shipped:** the srgb-clamp module grew a Home Manager half — a login oneshot
  (`niri-srgb-scanout-revive`, WantedBy graphical-session.target) that waits for niri's
  IPC plus a physical output, then off/on-cycles each non-Virtual output. Every login
  pays a ~3s blink; no boot can stay born-dead. Mid-session death has never been
  observed, but if it ever happens: `systemctl --user restart niri-srgb-scanout-revive`.
- Incidental: vkms grabbed **card0** this boot (simple-framebuffer vacated it after the
  NVIDIA takeover; the `by-path` symlink for card0 goes stale). Card numbers drift all
  the way down to 0 — never hard-code them.

Open questions moved here from §11.3: none remain for daily use. The archaeology items
(why July's v1 REGAMMA never showed, whether born-dead correlates with anything at all)
stay open but nothing depends on them.

---

## 12. Wrap-up (2026-08-08): effort concluded; next step = Calibrite colorimeter

> **Plan superseded by §14.3 (2026-08-15).** The meter exists now, but the objective
> changed: the MacBook is being sold, so capturing it comes before clamp validation.
> §12's step order (native → clamp verify) survives as §14.3 Priority 3.

The effort is done for daily use. Final state:

- **Steady state:** `clamp` mode (missing mode file also means clamp). Pipeline:
  `DEGAMMA_LUT` (sRGB decode) → `CTM` (§8 matrix) → `GAMMA_LUT` (sRGB OETF composed with
  the night-light ramp; single writer). Verified live at scanout (§11.2).
- **Born-dead boots fenced:** the `niri-srgb-scanout-revive` login oneshot off/on-cycles
  each physical output every login (§11.4). One ~3s blink per login is the cost.
- **Panic buttons:** cold/teal screen → `systemctl --user restart niri-srgb-scanout-revive`
  (or `niri msg output DP-3 off` / `on`). Stock colors → `echo off >
  ~/.config/niri/srgb-clamp-mode` + a revive restart.
- **Maintenance hazards:** a niri version bump can break the patch hunks (regen recipe in
  §8); a driver update can change legacy-prop behavior (the probes in §11.1 re-verify in
  minutes); born-dead is assumed racy, so watch for a login that stays cold *after* the
  blink.

**The one open follow-up: ground-truth measurement with a Calibrite colorimeter** (§7.1,
the gap every visual A/B leaves). What it settles: whether clamp-on actually lands on
sRGB, and whether the §8 matrix — derived from EDID primaries, which are routinely
approximate — should be replaced with a measured one (§7.4). The plan:

1. **Hardware:** a Calibrite colorimeter. ~~Before buying, check the exact model against
   ArgyllCMS's supported-instruments list: the older ColorChecker Display line (i1Display
   Pro heritage) has long-standing support, while the newer Display SL/HL models need a
   recent ArgyllCMS.~~ **STALE — see §14.1.** The ColorChecker Display Pro is
   discontinued; the meter actually bought is a Display Pro HL. DisplayCAL (flatpak or
   nixpkgs) is the frontend; ArgyllCMS `spotread`/`dispread` work standalone.
2. **Wayland caveat, why this still works:** we only need patch display + instrument
   reads. No videoLUT loading from the measurement tool is wanted (our correction lives
   in the CTM inside niri, and read-back-lies applies to anything a tool would try to
   verify anyway). Quiesce the night light during every measurement session.
3. **Measure native primaries** with mode `off`: full-field R/G/B patches, read xy.
   Compare against the EDID primaries in §10. If they differ materially, recompute the
   §8 matrix from the measured primaries and re-derive the patch constants.
4. **Verify the clamp** with mode `clamp`: measure sRGB primary/secondary patches and
   compute ΔE against the sRGB reference. Success = clamp-on lands the saturated
   patches at low single-digit ΔE while clamp-off shows the oversaturation gap.
   Grays should stay untouched in both modes (row sums = 1.0).
5. **Record the numbers here** as §12.1, replacing "looks right" with measurements, and
   close §7 items 1, 4, and 5 in one pass.

---

## 13. Turned off (2026-08-12): the clamp works, the trade-off isn't worth it

`my.desktop.niri.srgbClamp.enable = false`. Back to stock nixpkgs niri, no patch, no
revive oneshot, no login blink. Everything stays in the tree; §6 still resumes it.

**Why, and it is not because it failed.** Side-by-side against a MacBook on
`wide-gamut.com/test` (night light matched at 3100K on both machines), the clamp did
exactly what it is built to do: the monitor stopped reporting wide gamut, and
wide-gamut-tagged content flattened to sRGB along with the oversaturated UI. macOS
color-manages **per surface**, so it renders sRGB content accurately *and* ProPhoto/P3
content at full panel gamut. One fixed CTM on the whole display cannot tell those apart.
So the clamp trades correct sRGB for lost wide gamut, and the goal here was "look like
macOS", which needs both.

The right fix is per-surface color management, i.e. the Wayland `color-management-v1`
protocol (merged upstream Feb 2025, wayland-protocols 1.41). niri's stated plan is to
wait for cosmic-comp to implement it and copy from there. That is the thing to watch;
when it lands, this whole patch becomes deletable rather than resumable.

**Also unresolved, and now moot:** the §8 matrix was never validated against a measured
panel. The one hypothesis this session did not get to test was over-correction (EDID
primaries overstating the panel, so the clamp pulls colors *inside* sRGB and reads flat
next to the Mac). If the clamp is ever resumed, that is the first thing to check, and
the cheap way in is graduated `clamp-25/50/75` modes tuned by eye against the Mac. No
colorimeter needed for that; the Calibrite plan in §12 is only needed for absolute
accuracy, which was never actually the goal.

**One regression to know about:** the born-dead-boot revive (§11.4) lived in this module
and goes away with it. Nothing depends on it now except the night light, which shares the
same pipeline. If a cold boot comes up with no night light, the manual panic button is
still `niri msg output DP-3 off` then `on`.

`~/.config/niri/srgb-clamp-mode` was left at `off` and is now inert (stock niri ignores
it), so a resume comes back up unclamped rather than surprising you.

> **Superseded in part by §14 (2026-08-15).** The "no colorimeter needed" call above was
> made when the MacBook was assumed to stay available as a live reference. It is being
> sold. A meter has been bought and the objective has changed accordingly.

---

## 14. Restart (2026-08-15): meter bought, and the reference is leaving

Two things changed at once, and the second matters more than the first.

1. A colorimeter was purchased (below).
2. **The MacBook is being sold.** It has been the reference for this entire effort, every
   visual A/B in §11–§13 was against it, and once it ships the reference is gone
   permanently.

That converts an open-ended accuracy project into a **deadline-driven capture job**. The
priority order below is driven by irreversibility, not by importance.

### §14.1 Hardware: Calibrite Display Pro HL (CCDIS3HL), $279

Bought new, not used: colorimeter filters drift measurably over ~5 years, and an
instrument whose whole job is to be a trusted reference after the Mac is gone should not
have an unknown service history.

**Why this model, correcting §12.1.** §12 recommended "the older ColorChecker Display
line (i1Display Pro heritage)". That advice is **dead**: the ColorChecker Display Pro
(CCDIS3) is discontinued and replaced by this exact unit (CCDIS3HL). §12's framing of
SL/HL as the risky newer option is still directionally true on the software side, but
there is no longer a supported-and-current alternative to choose instead.

**Why Pro HL over Plus HL ($339).** The Plus adds 10,000 nits (vs 3,000), projector
support, Rec.2020 1886, and Apple Pro Display Calibrator integration. None applies: the
LG does a few hundred nits, the MacBook peaks ~1600 in HDR bursts, SDR patches will be
read near 120, there is no projector, and every Plus-exclusive feature ships through
Calibrite PROFILER, which is macOS/Windows only. This machine drives the meter with
ArgyllCMS. The $60 buys capability the OS cannot reach.

**Why the HL generation is right for the job anyway.** The MacBook Pro is mini-LED. The
HL sensor was designed for mini-LED and OLED spectra; the pre-HL Pro predates both.
Colorimeter spectral mismatch on the wrong backlight class is worth ΔE 2–3, which is the
same magnitude as the difference this whole effort is chasing. For measuring that
specific Mac, HL is the correct instrument, not merely the current one.

### §14.2 The Linux support risk, and the day-one test

**This is not a documented-supported instrument.** Established this session:

- ArgyllCMS's official changelog through **v3.5.0 (2026-02-04) contains zero mentions of
  any HL model.** Support is not deliberate; it rides on the HL being an i1d3 internally
  with the same unlock code, which is forum-grade evidence, not vendor or author
  confirmation.
- There is at least one report of a Display **Plus** HL hanging at "Setting up the
  instrument" under DisplayCAL.
- nixpkgs ships **argyllcms 3.4.1** (and `displaycal` 3.9.17). Inspected directly at
  `/nix/store/…-argyllcms-3.4.1/etc/udev/rules.d/55-Argyll.rules`: of 33 rules, the i1d3
  family is whitelisted by exactly one product ID —
  `ATTRS{idVendor}=="0765", ATTRS{idProduct}=="5020"`.
- Best available evidence says the Pro HL also enumerates as `0765:5020`. Unconfirmed.

**Test it inside the Amazon return window, before doing anything else:**

```
lsusb | grep -i 0765
spotread -?
```

| Result | Meaning | Action |
|---|---|---|
| `lsusb` shows nothing | dead unit or USB-C adapter fault | return |
| `0765:` present, PID != `5020` | nothing to fix: the module's rule matches the vendor, not one product | **keep**, and record the real pair here |
| enumerates, but `spotread` reports "Don't know unlock code" / hangs at instrument setup | protocol-level, not fixable downstream | return; hunt a used CCDIS3 |

The middle row is the most likely outcome and is not a failure. If Argyll 3.4.1
turns out to be the blocker, upstream is at 3.5.0 and an overlay bump is a small,
well-understood change. (Rechecked 2026-08-15: nixpkgs unstable still ships 3.4.1.)

#### §14.2a What landed on 2026-08-15, and one correction

ArgyllCMS is now a feature module on this host: `my.hardware.argyllcms.enable` in
`modules/features/hardware/argyllcms.nix`. The CLI (`spotread`, `dispcal`, `dispread`,
`colprof`) ships at the Home Manager level and is on `PATH`, so the `nix shell` in the
test above is no longer needed. Verified live after the rebuild.

**Correction to the middle row's original advice**, which said to add
`services.udev.packages = [ pkgs.argyllcms ]`. That does not build. nixpkgs' udev rules
check greps for `IMPORT{program}="<relative path>"` without skipping comments, and
`55-Argyll.rules` ships a commented-out `IMPORT{program}="usb_id --export %p"`, so the
check stops with `usb_id is called in udev rules but not installed by udev`. Those rules
also grant access through `GROUP="colord"`, a group this host does not have. The module
therefore ships its own `60-argyllcms-colorimeter.rules` granting `uaccess` to **all of
vendor `0765`**, the same pattern `input/mouse-dpi/` uses for the mice. Matching the
vendor rather than a product ID is what makes the unconfirmed HL product ID a non-issue:
access does not depend on which PID the meter turns out to report.

Still untested at the time of writing: the meter has not been plugged in, so `lsusb`
shows no `0765` device and nothing above the udev layer is proven. The return-window test
is the next action.

#### §14.2b The meter test, run 2026-08-16: PASSED, keep the unit

Plugged in for the first time. All three of §14.2's uncertainties are now settled.

**It enumerates as `0765:5020`** — `X-Rite, Inc. / i1Display3`. That is the *exact* pair
Argyll's own `55-Argyll.rules` whitelists, so the Display Pro HL is an i1d3 down to the
product ID and the §14.2 guess was right. The vendor-wide rule in
`60-argyllcms-colorimeter.rules` was belt-and-braces, not a rescue. It stays anyway: it
costs nothing and it is why a future meter needs no code change.

**The unlock code works.** ArgyllCMS 3.4.1 opens the instrument, identifies it, and lists
it as port 1, `X-Rite i1 DisplayPro, ColorMunki Display`. The §14.2 failure row ("Don't
know unlock code" / hangs at instrument setup) did not fire, which is the outcome the
whole forum-grade-evidence worry was about. No overlay bump to 3.5.0 is needed.

**But the spectral corrections are missing, and this is a real problem.** `-y` offers
exactly two types:

```
-y n|l    i1D3: Non-Refresh display [Default,CB1]
   r|c    i1D3: Refresh display [CB2]
```

That is the bare generic fallback list. `-Y y` (read even the slow serial-specific types
off the instrument) adds nothing, and nixpkgs' argyllcms ships **zero** `.ccss`/`.ccmx`
files. So there is no mini-LED type, no OLED type, no wide-gamut-LCD type — nothing that
matches either panel actually being measured.

This is precisely the ΔE 2–3 that §14.3 warns is "the same magnitude as the difference
this whole effort is chasing", and it lands worse here than the warning implies. The
errors do **not** cancel in the LG-vs-Mac comparison, because the two panels have
different emission spectra (wide-gamut IPS vs mini-LED), so the comparison carries the
*difference of two different errors*. The comparison is the entire deliverable.

**Where corrections come from, in descending order of fit.** Established 2026-08-16:

1. **A panel-specific `.ccss` from the community database**
   ([colorimetercorrections.displaycal.net](https://colorimetercorrections.displaycal.net/)).
   Best fit, and portable: a CCSS is *display-side* spectral data, and the i1d3 supplies
   its own sensitivity curves from firmware, so a CCSS contributed from someone else's
   i1d3 for the same panel or panel family works on ours. It blocks scripted fetches;
   use a browser. This is the only route with a plausible WLED-PFS or mini-LED match.
2. **The vendor `.edr` set**, via `oeminst` on the i1Profiler installer. Adds six types:
   CRT, LCD CCFL IPS, LCD CCFL Wide Gamut IPS, LCD RGB LED IPS, LCD White LED IPS,
   Projector. **None of them is mini-LED and none is WLED PFS/KSF**, so this is a better
   baseline than generic but not a match for either panel here. The download needs a
   `my.xrite.com` account; there is no direct link. Do not take it from a third-party
   mirror: a tampered EDR silently corrupts the measurements, which is a worse failure
   than malware because it looks like data.
3. **A `.ccmx`** for the specific display model, same database. Weaker than a CCSS
   (a fixed 3×3 rather than a spectral fit) but usable.

**Applying one does not need `oeminst` at all.** `spotread -X file.ccss` and
`spotread -X file.ccmx` take a file directly. `oeminst` is only needed to promote them
into the `-y` menu. `ccxxmake` can roll our own, but that needs a spectrophotometer we do
not have.

**Sequencing: still corrections before the session, but for a weaker reason than first
recorded here.** The original claim in this section was that a `.ccmx` can be applied to
logged readings retroactively while a `.ccss` cannot. That overstates it. On an i1d3 both
resolve to a 3×3 on the same raw sensor data, so re-correcting logged XYZ is
mathematically possible either way. The real obstacle is practical: Argyll applies
corrections at measurement time and offers no supported path to re-correct a finished
log, and reconstructing the generic matrix to undo it is error-prone work nobody wants to
be doing after the Mac has shipped. Measure with the correction you intend to keep, and
record its filename in `NOTES.md` so the option survives at all.

### §14.3 Revised objective (this replaces §12's plan)

§12's plan assumed the goal was **absolute sRGB accuracy** and that clamp validation was
step one. Both assumptions are now wrong. §13 established the actual goal is "look like
the MacBook", and §14 establishes the MacBook is leaving. So:

**Priority 1 — capture the Mac. Irreversible deadline, do this first.**
Measure **both machines in one sitting**: same meter, same evening, same room lighting.
Cross-session measurements drift by enough to muddy exactly the small differences at
issue, and after the sale the pairing can never be redone.

Preconditions on the Mac: **True Tone off, Night Shift off, auto-brightness off** (True
Tone especially — it tracks ambient light and will silently poison every reading).
Record the exact brightness slider position and which profile is selected in
Displays → Color Profile. On the LG: night light off, 30 min warm-up.

No software needs to be installed on the Mac. `spotread` reads whatever the sensor sees;
run it from this machine, hold the sensor to the MacBook panel, and advance full-screen
patches on the Mac by hand. That also avoids leaving anything on a machine about to be
wiped and sold.

Capture, per display:

1. **White**, full-field 100% — xyY. The single least recoverable number.
2. **Primaries**, full-field R / G / B — xy.
3. **Black**, for contrast.
4. **Gray ramp**, 0/10/…/100% — Y and xy (gamma tracking + neutral drift).
5. **A 24-patch ColorChecker-style set of known sRGB values** — XYZ or Lab. This is the
   actual target file: "what does this input code look like on the Mac".

Pick the correct spectral correction per panel (mini-LED vs IPS). An uncorrected
colorimeter can sit ΔE 2–3 off on white, which is the size of the whole effect.

**Priority 2 — the honest deflation, recorded up front so the results are read correctly.**
If macOS is color-managing correctly then sRGB `#FF0000` lands on sRGB red *by
definition*, and the "Mac values" are simply the sRGB spec, which is published and free.
What is genuinely per-unit and unrecoverable is **how the Mac deviates from spec**, plus
its white point and luminance. Expect the Mac to measure close to spec and the target to
collapse to "hit sRGB". That is a fine outcome; it just means the meter's lasting value
is on the LG, not on the Mac.

**Priority 3 — everything §12 wanted, now unblocked and no longer time-critical.**
Measure the LG's native primaries and compare against the EDID values in §10; recompute
the §8 matrix if they differ materially; test the §13 over-correction hypothesis with
numbers instead of eyes; decide whether the clamp comes back at full or partial strength.

### §14.4 Sequencing note

**No rebuild is needed to start.** The current state (clamp module disabled, stock niri,
`CTM` and `DEGAMMA_LUT` both blob 0) *is* the "measure native panel" state §12 step 3
asked for. Measure first, decide about resuming the clamp second.

The white-point gap is worth attacking in hardware while the meter is out: the §8 matrix
has row sums = 1.0, so grays pass through untouched and the neutral axis stays at LG's
factory default forever. Argyll's interactive `dispcal` adjustment mode plus the LG's
OSD RGB gains (Picture → Color Adjust → Color Temp → User) fixes that with no bit loss
and no software correction at all. This is the one improvement the clamp architecturally
cannot deliver, and it is independent of whether the clamp ever comes back.

### §14.5 Where the numbers go

The executable form of everything below — the return-window meter test, the
preconditions, the exact `spotread` invocations, and the patch-display tool that shows
the targets on both machines — is [`2026-08-16_capture-runbook.md`](./2026-08-16_capture-runbook.md), which is dated by
first writing and edited in place to stay true. This section stays the *record* of what
was decided; the runbook is what you follow with the meter in your hand. Its §5 also
records a gap in §14.3's capture list: "primaries R/G/B" measures native panel gamut on
the unmanaged LG but sRGB-red-on-this-panel on the color-managed Mac, which are not the
same quantity and must not be compared as if they were.

Raw instrument output goes in `subsystems/color-management/measurements/<YYYY-MM-DD>/<display>/`
(committed — it outlives the Mac), summarised here as §14.6 with the comparison and the
ΔE table. See that directory's README for the per-session conventions, in particular the
`NOTES.md` recording meter, correction, and display settings: a reading without its
conditions is not a measurement. §14.6 now exists.

### §14.6 The measurements (2026-08-16)

Both displays, one sitting, one meter, one room. This is the section the rest of the
document has been waiting for; everything above this line was theory, plumbing, or
eyeballing. Raw output in
[`measurements/2026-08-16/`](./measurements/2026-08-16/), conditions in each
`NOTES.md`, produced by [`tools/`](./tools/) and analysed by `tools/analyze.py`.

**Instrument caveat, applying to every absolute number here.** The meter ran on its
generic `-y l` type with no spectral correction, because none matching either panel
exists (§14.2b). Expect ~ΔE 2–3 of absolute error, worst on white and on fully
saturated primaries. Every *relative* comparison below is far more trustworthy than
that, because the session noise floor measured **0.08–0.14 ΔE** — repeat runs, and
white versus gray 100% which are the same patch taken 18 readings apart.

#### §14.6.1 The two displays

| | MacBook Pro | LG "HDR 4K" (DP-3) |
|---|---|---|
| White luminance | 69.8 cd/m² (working brightness) | **103.2 cd/m²** |
| White xy | 0.3149, 0.3383 | **0.3037, 0.3117** |
| CCT | 6331 K | **7237 K** |
| Δu'v' from D65 | 0.0056 | **0.0109** |
| Black | below meter noise | 0.1410 cd/m², contrast 732:1 |
| Gamma across the ramp | **2.19–2.20** | 2.05–2.21 |
| ColorChecker mean ΔE00 | **0.73** | **2.06** |
| ColorChecker max ΔE00 | 1.24 | 5.35 (orange) |
| Patches over ΔE 2.0 | **0 of 24** | **10 of 24** |

**The MacBook is a reference display.** Mean ΔE 0.73 against sRGB with nothing over
1.24, gamma flat to a hundredth across the whole ramp, neutral drift ≤0.0006 Δu'v'.
macOS colour-manages correctly and the panel tracks it. §14.3's Priority 2 deflation
is confirmed with numbers: "what the Mac looks like" *is* the sRGB spec, which is
published and free. Its per-unit, unrecoverable numbers are the ones in the table.

**The LG is roughly three times worse and runs cold and bright.** 906 K above the
Mac, 48% brighter, and its gray ramp sags to 2.05 at the bottom where the Mac holds
2.19.

#### §14.6.2 The finding: this panel is not wide gamut, and §13's hypothesis is confirmed

The LG's measured primaries sit far inside what its EDID claims:

| | measured | EDID claims | sRGB spec |
|---|---|---|---|
| Red | 0.6494, 0.3409 | 0.680, 0.315 | 0.640, 0.330 |
| Green | 0.3027, 0.6364 | 0.280, 0.674 | 0.300, 0.600 |
| Blue | 0.1492, 0.0592 | 0.152, 0.050 | 0.150, 0.060 |

As xy triangle area, against sRGB = 1.00:

- **measured panel — 1.10×**
- EDID claim — 1.32× (what the §8 matrix assumed)
- DCI-P3 — 1.36×
- MacBook, P3-tagged — 1.35×

**This panel is 10% wider than sRGB, not the ~95% DCI-P3 its EDID advertises.**
§10's "~95% DCI-P3" and every conclusion resting on it were wrong, and the error was
not small: **EDID overstates the panel's excess over sRGB by 3.3×.** Per primary the
matrix would over-correct by 3.0× on red, 2.1× on green, and 9.1× on blue.

**That confirms §13's untested over-correction hypothesis, and it explains the whole
effort.** The §8 matrix was derived from EDID primaries. Feeding it a gamut 3.3×
wider than the real one makes it pull saturated colours *well inside* sRGB. That is
exactly what "the clamp read flat next to the Mac" was. The clamp was not
marginal because gamut mapping is a marginal idea; it was wrong because its input
was wrong. §7 item 4 ("verify the §8 matrix itself") and §7 item 5 ("re-derive
whether barely-visible is expected or a bug") both close here: it was a bug, in the
constants.

It also explains §1's Phase 1 result. Real oversaturation on this panel is small, so
even a correct correction has little to remove — the payoff was always going to be
modest, and the version that shipped overshot it in the opposite direction.

**Chrome was not colour-managing, and that was tested rather than assumed.** The
first read of these numbers looked like a colour-management artifact, since LG red
landed 0.0026 from Mac red. `measurements/2026-08-16/lg-dp3/01-p3-patches.txt`
settles it: P3-tagged primaries rendered within **0.0002** of the sRGB-tagged ones,
an order of magnitude below the noise floor. Under stock niri Chrome clamps
`color(display-p3)` to sRGB and sends raw codes, so the sRGB run is the native panel
gamut.

#### §14.6.3 What per-surface colour management is actually worth

The MacBook renders Display P3 to spec (red within 0.0068, green 0.0025, blue
0.0020) and reaches **1.35× the sRGB area** for tagged content while rendering
untagged sRGB at ΔE 0.73. Both at once, which is the thing §13 says one fixed CTM
cannot do.

The blue row of that comparison is the best evidence in the session that the whole
chain is sound: sRGB and Display P3 share an *identical* blue primary, and the Mac's
sRGB-tagged and P3-tagged blues differ by 0.0002. A broken pipeline cannot produce
that by accident.

#### §14.6.4 What to do, in priority order

1. **Fix the white point in the LG's OSD, not in software.** 7237 K against D65's
   6504 K and the Mac's 6331 K, Δu'v' 0.0109, is the largest single visible
   difference between the two displays and the one thing the CTM architecturally
   cannot touch (row sums = 1.0 ⇒ grays pass through). §14.4 called this out before
   there were numbers; there are numbers now.

   **And it is scriptable**, which §14.4 assumed it would not be. `ddcutil` reaches
   this panel over DDC/CI (`my.hardware.ddcutil.enable`), despite DisplayPort on the
   NVIDIA proprietary driver being the combination usually reported broken. The
   starting state it reports:

   | VCP | control | value |
   |---|---|---|
   | `0x10` | brightness | 32 / 100 → the 103.2 cd/m² measured above |
   | `0x12` | contrast | 70 / 100 |
   | `0x14` | colour preset | **6500 K** |
   | `0x16` / `0x18` / `0x1a` | R / G / B gain | **50 / 50 / 50**, i.e. neutral |

   **The panel is set to 6500 K and measures 7237 K.** That is a ~730 K factory
   error, not a misconfiguration, and the gains sitting at neutral mean the full
   correction range is still available. `ddcutil setvcp 16|18|1a <v>` plus a
   `spotread` after each step is a closed loop that needs no hands on the monitor,
   so the calibration can be scripted the same way the capture was.
2. **Bring the brightness down** to somewhere near the Mac's 69.8 cd/m² if matching
   is the goal. It is currently 103.2 at `0x10` = 32/100, and that VCP code is
   writable, so this is one `ddcutil setvcp 10 <v>` and a confirming reading.
3. **Do not resurrect the clamp with the §8 matrix.** It is built on primaries that
   overstate this panel by 3.3× and will over-correct by roughly that much. If the
   clamp is ever revived, re-derive the matrix from the measured primaries in
   §14.6.2. The graduated `clamp-25/50/75` idea from §13 is now unnecessary: the
   right strength is computable rather than eyeballed, and it is roughly a third of
   what shipped.
4. **Reconsider whether the clamp is worth reviving at all.** At 1.10× sRGB the
   oversaturation being corrected is small, and §13's objection stands unchanged:
   one fixed CTM still cannot keep wide-gamut content while fixing sRGB content.
   Waiting for `color-management-v1` in niri remains the right call, and the
   argument for waiting is now stronger, not weaker.
5. **Source a spectral correction before any of this is treated as absolute**
   (§14.2b). The relative findings above survive it; the absolute white point does
   not.

---

## 15. Where this stands, and what happens next (2026-08-16)

§14.6 is the finding. This section is the handoff: what is true right now, what to check
after a reboot, and the order to do the remaining work in.

### §15.1 Current state

- **Clamp: OFF** (`my.desktop.niri.srgbClamp.enable = false`). Stock nixpkgs niri, no
  patch, no revive oneshot, no login blink. §6 still resumes it, but §14.6.2 is now a
  reason not to resume it as written.
- **Meter: working and packaged.** Calibrite Display Pro HL, `0765:5020`, an i1d3.
  `my.hardware.argyllcms.enable`. No spectral correction available (§14.2b) — this is
  the one open weakness in every absolute number recorded.
- **The LG's OSD is scriptable** (`my.hardware.ddcutil.enable`). DDC/CI works over
  DisplayPort on the NVIDIA proprietary driver here, which is the combination usually
  reported broken. Starting values are in §14.6.4 item 1.
- **Night light: back on**, Noctalia's, forced 3100 K. It was disabled for the
  measurement session and restored.
- **Both displays measured**, one sitting, in `measurements/2026-08-16/`. Session noise
  floor 0.08–0.14 ΔE. Committed, because once the MacBook ships those numbers exist
  nowhere else.
- **Capture tooling** in `tools/`, plus `2026-08-16_capture-runbook.md`. A full LG run is one
  command; a Mac run is one keypress per patch.

### §15.2 After a reboot, check these three things

Cheap, and each one has bitten before.

1. **`ddcutil detect` still finds the panel.** The I2C bus number is *not* stable —
   it was `/dev/i2c-9` this session, and the DRM card number drifts too (§11.3 saw
   card1, card2 and card3 across boots). Never hard-code either.
2. **The night light is actually warm**, not merely running. A cold-looking screen
   while `wlsunset -t 3100` is alive means the colour pipeline is dead at scanout, the
   born-dead-boot failure of §11.4. The clamp's revive oneshot went away with §13, so
   the panic button is manual: `niri msg output DP-3 off` then `on`. A VT switch will
   *not* fix it; only a full modeset re-arms the hardware.
3. **Read-back still lies.** A stored blob proves the driver accepted a value, never
   that hardware scans it out. Learned four times in this document. Judge by eye or by
   meter, never by `drm_info`.

### §15.3 The work, in order

**Priority 0 — if the MacBook has not shipped: source a spectral correction and
re-capture it.** This is the only item with a deadline and it is the last chance at it.
Every absolute number for the Mac is currently carrying ~ΔE 2–3 of uncorrected
colorimeter error (§14.2b), and once the machine is gone that error is frozen into the
record permanently. A CCSS from
[colorimetercorrections.displaycal.net](https://colorimetercorrections.displaycal.net/)
costs a browser visit; re-running the capture costs ten minutes with
`tools/measure-paced.py`. If the Mac is already gone, skip this and accept that its
numbers are provisional forever — the *relative* findings in §14.6 survive regardless.

**Priority 1 — calibrate the LG's white point over DDC/CI.** The largest visible
difference between the two displays, and now a software loop rather than a hands-on-the-
monitor job:

```
ddcutil setvcp 16 <r>   # / 18 <g> / 1a <b>, from 50/50/50
spotread -e -x -y l -Y a
```

Adjust, measure, repeat. Two things to decide before starting:

- **Target the Mac's measured white (0.3149, 0.3383) rather than textbook D65.** The
  goal is the pairing, and one instrument saw both panels in one sitting, which is the
  only honest link between them. Chasing D65 instead would be chasing a spec the meter
  cannot currently locate on either panel.
- **Do not expect to land it exactly.** Meter error differs by panel spectrum, so
  matching measured numbers across two different panels leaves a residual nobody can
  remove without Priority 0. That residual is small next to what is being fixed: the LG
  is ~900 K from the Mac and ~730 K from its own 6500 K preset, both far outside the
  instrument's uncertainty. Closing most of that gap is unambiguously correct; the last
  few hundred Kelvin are not worth chasing without a CCSS.

**Priority 2 — brightness.** `ddcutil setvcp 10 <v>` from 32/100, targeting the Mac's
69.8 cd/m² (currently 103.2). One write and a confirming reading. Worth doing in the
same sitting as Priority 1, since white luminance and white point are judged together.

**Priority 3 — re-measure and record.** A full LG capture is one command
(`tools/run-lg-session.py`). Append the result as §14.7 with the before/after. The
point of the tooling is that verification is now cheap enough to actually do.

**Priority 4 — the clamp, and whether it ever comes back.** §14.6.2 says the §8 matrix
over-corrects by ~3.3× because it was derived from EDID primaries that overstate this
panel. So: never resurrect it with those constants. If it is ever revived, re-derive
from the measured primaries in §14.6.2 — and note that at 1.10× sRGB there is little
oversaturation left to correct, which makes the case for reviving it weak. §13's
objection is untouched by any of this: one fixed CTM still cannot keep wide-gamut
content while fixing sRGB content. **Waiting for `color-management-v1` in niri remains
the right call, and §14.6 strengthens rather than weakens that.** Watch for
cosmic-comp's implementation, which is what niri has said it will follow.

---

## 16. The fix, derived and shipped (2026-08-17)

§14.6 measured the panel and §15 planned the work. This section is the work: what the
data says the gap actually is, a correction to one of §14.6's own numbers, the matrix
re-derived from the measurements, and the piece of evidence that finally isolates the
problem to the panel rather than the pipeline.

### §16.1 The Moonlight experiment: the panel is the problem, proven

The cleanest evidence in this document arrived by accident, at no cost, from the remote
desktop subsystem built for unrelated reasons.

With Sunshine running on this host, the operator connected from the MacBook over
Moonlight across the tailnet and reported the streamed NixOS desktop looking **correct on
the Mac's panel** while the same desktop on the LG, two feet away, looked wrong.

```
Nix framebuffer -> Sunshine -> Moonlight -> macOS -> Mac panel   = correct
Nix framebuffer -> niri scanout -> DP -> LG panel                = wrong
```

**One source, one set of pixels, two panels, opposite verdicts.** That isolates the fault
completely:

- **The NixOS desktop's colours are correct.** Wrong content would look wrong on both. It
  does not. niri's rendering, the compositor's output, the applications' colours: all
  fine as authored.
- **The fault is the LG displaying correct sRGB content on primaries and a white point
  that are not sRGB.** Which is precisely what §14.6.2 measured.

This closes a question §14.6 could not answer and that consumed a chunk of this session.
Asked whether the reference was the Mac's own screen or the Mac driving the LG, the
operator answered "both, they look alike to me", which reads as *the panel is innocent
and the source is guilty* and sent the investigation toward signal encoding, output
colour range, and per-surface colour management. All of it was wrong. The Moonlight
observation is far stronger evidence than that recollection, because it is a live A/B of
identical content rather than a remembered impression, and it points the other way.

**The methodological lesson, and it is the same one §11 and §14 both learned:** an
impression of two displays seen at different times is not data. Chromatic adaptation is
powerful enough to make a 900 K white-point difference nearly invisible when only one
panel is in view. Every conclusion in this document that came from eyeballing one display
at a time has been wrong; every conclusion from an instrument, or from a simultaneous A/B
of identical content, has held.

**Caveat, so this is not oversold.** Sunshine encodes to limited-range YCbCr and macOS
colour-manages the decoded result to the Mac's panel, so "correct on the Mac" includes
work the LG never receives. That does not weaken the conclusion. The point is not that
the stream is colorimetrically pristine; it is that the *same* content reads correct on
one panel and wrong on the other, which no property of the source can explain.

### §16.2 What the gap actually is: green and yellow

Per-patch ΔE00 between the two displays, each adapted to its **own** white, which is what
the eye does when looking at one screen at a time. Computed from
`measurements/2026-08-16/*/00-srgb-patches.txt`:

| patch | ΔE00 | | patch | ΔE00 |
|---|---|---|---|---|
| CC07 orange | 4.26 | | CC14 green | 2.46 |
| RED primary | 4.10 | | MAGENTA | 2.21 |
| CC12 orange yellow | 4.03 | | CC20 neutral 8 | 1.41 |
| CC16 yellow | 3.88 | | CC19 white | 0.58 |
| BLUE primary | 3.86 | | CC22 neutral 5 | 0.65 |
| YELLOW | 3.77 | | CC23 neutral 3.5 | 0.43 |
| GREEN primary | 3.36 | | WHITE | 0.00 |

Mean 2.08. **The neutrals agree and the saturated colours do not**, which is the
signature of a gamut difference rather than a tone-response or white-balance one, and it
matches the operator's own description of the problem as "greens and white".

Measured against the sRGB spec directly, the divergence is unambiguous (ΔE76, each under
its own white):

| | LG | MacBook |
|---|---|---|
| Red | 17.02 | 14.33 |
| **Green** | **15.91** | **2.08** |
| Blue | 4.02 | 2.03 |
| Cyan | 2.39 | 0.90 |
| Magenta | 2.18 | 2.04 |
| **Yellow** | **18.75** | **3.20** |

Primary chromaticities behind those numbers:

| | LG measured | MacBook measured | sRGB spec |
|---|---|---|---|
| Red | 0.6494, 0.3409 | 0.6489, 0.3383 | 0.6400, 0.3300 |
| **Green** | **0.3027, 0.6364** | **0.3005, 0.6056** | **0.3000, 0.6000** |
| Blue | 0.1492, 0.0592 | 0.1489, 0.0615 | 0.1500, 0.0600 |

**The Mac's green sits on spec. The LG's is oversaturated by Δy 0.036.** Yellow is worse
than either because yellow is red plus green and inherits the error. Blue is fine on both
and was never the problem.

**Read the red row with suspicion, and this matters.** Both displays are ΔE 14–17 from
spec on red. The MacBook is otherwise a reference display at ΔE 0.73 mean across the
ColorChecker (§14.6.1), and a reference display does not miss its own red primary by 14.
That is the missing spectral correction (§14.2b) landing exactly where §14.2b predicted
it would: on the fully saturated primaries. **Red is therefore instrument error common to
both and carries no signal.** Green is the opposite case: the two displays *diverge*
there, 15.91 against 2.08, and a common-mode instrument error cannot produce divergence.
Green is real. This is why the fix targets green and why the red number is not evidence
of anything.

### §16.3 Correction to §14.6.1: the LG's gamma is fine

§14.6.1 records the LG's gamma as "2.05–2.21" against the MacBook's "2.19–2.20" and §14.6
calls the low end a sag. **That is an artifact of the analysis, not a property of the
panel.** The figure was computed without subtracting the panel's black floor.

The LG has a real black at 0.1410 cd/m²; the MacBook's measured below the meter's noise
floor at its working brightness. Normalising the LG's ramp against white *without*
removing that offset inflates every low-end reading and drags the implied exponent down.
Black-subtracted, from the same raw files:

| gray | LG | MacBook |
|---|---|---|
| 10% | 2.097 | 2.178 |
| 30% | 2.192 | 2.179 |
| 50% | 2.233 | 2.178 |
| 70% | 2.237 | 2.176 |
| 90% | 2.196 | 2.126 |

**The LG tracks 2.10–2.24 and runs slightly *above* 2.2 through the midtones.** There is
no transfer-curve fault and nothing to fix. Un-subtracted, the LG's 10% point yields
2.029, which is where the "2.05" came from.

This also kills a hypothesis worth recording as dead: the sag looked like the fingerprint
of a limited-range signal being expanded as full range, which is the classic NVIDIA-on-
Linux failure and would have explained lifted blacks, low contrast, and a soft bottom end
all at once. It is not happening. The ramp is a clean power law once the black floor is
accounted for, and the Moonlight result in §16.1 independently confirms the signal
leaving this machine is correct.

The LG's genuinely poor number is **contrast, 733:1**, against a MacBook whose black the
meter could not measure. That is IPS against mini-LED with local dimming, it is panel
hardware, and no source, setting, or matrix will change it. It is the one gap on this list
that is not fixable and it should stop being investigated.

### §16.4 The matrix, re-derived from measurement

§14.6.4 item 3 said never to resurrect the clamp with the §8 constants, and to re-derive
from the measured primaries if it were ever revived. Done.

Derivation, in linear light, both matrices normalised to the panel's **measured** white
rather than textbook D65:

```
CTM = M_panel⁻¹ · M_sRGB
```

Normalising to the measured white is deliberate. It makes the CTM a pure chromaticity
correction that leaves the panel's own white exactly where it is, which is required
because white is fixed separately in the panel's gains (§16.5) and the two must not fight.
Row sums are 1.0 either way; using D65 would additionally assume a white this panel
demonstrably does not have.

| | correct (measured primaries) | shipped (EDID primaries) |
|---|---|---|
| row 0 | `+0.968115  +0.029046  +0.002839` | `+0.887  +0.131  −0.018` |
| row 1 | `−0.006819  +1.005887  +0.000931` | `+0.038  +0.936  +0.026` |
| row 2 | `+0.011806  +0.043628  +0.944565` | `+0.012  +0.060  +0.928` |

Summed off-diagonal magnitude: **0.1883 correct against 0.5345 shipped. The correct clamp
is 35% the strength of what shipped**, quantifying §14.6.2's 3.3× over-correction from the
other direction and confirming §13's hypothesis a second way.

By construction the matrix lands every primary exactly on the sRGB spec, so the LG's
green goes from ΔE 15.91 to ~0 against the ideal, matching what the MacBook already does.

Constants as shipped, row-major S31.32 sign-magnitude, entry [3] negative:

```
0xf7d6680f,          0x076f8d19,  0x00ba0ad8,
0x8000000001bee132,  0x10181d568, 0x003d0bca,
0x0305bbd9,          0x0b2b3cd5,  0xf1cf0752,
```

**Row sums are forced to exactly 2^32 in integer fixed point**, not left to rounding. A
row summing to 0.999999 would tint and darken every gray by a hair; forcing the integers
guarantees grays and white pass through bit-exact and the clamp cannot disturb the white
point fix.

**Known and accepted:** entry [4] is 1.005887, above unity, so fully saturated sRGB green
requires 0.6% more green than the panel emits at full drive and clips by that much. This
is inherent, not a derivation error: the panel's green primary carries 69.3% of white
luminance where sRGB's carries 71.5%, so sRGB green cannot be reached at any drive level.
The loss is below ΔE 0.5 and affects only fully saturated green. Scaling the matrix to
avoid it would darken everything and break the row sums, which is a worse trade.

**Verification, because a wrong matrix is invisible until it ships.** Three independent
checks ran before the build:

1. **Encoder and convention.** Decoding the *shipped* constants reproduces an independent
   EDID-derived rebuild to within 0.011 across all nine entries, with matching signs and
   row sums of exactly 1.0. That confirms the S31.32 sign-magnitude format, the row-major
   order, and the derivation method all at once, using the one matrix whose provenance was
   already known.
2. **Fixed-point row sums.** All three rows sum to exactly 2^32 as integers.
3. **The built binary.** All nine new constants present as little-endian u64, all nine old
   constants absent, and the patch's own string literals present. Read from the binary
   rather than inferred from the build succeeding.

Check 3 caught nothing but did expose a process trap worth recording: the first search
reported one constant missing, which was a transposed byte pair in the *search pattern*,
not a fault in the data. **A negative result from a hand-written byte search is not
evidence until the search itself is verified**, which is the byte-level cousin of §15.2's
"read-back still lies".

### §16.5 White: the target, and a number §15.3 got wrong

The CTM leaves white untouched by construction, so white is a separate fix, and it is a
panel fault rather than a software one. The LG is set to its **6500 K preset and measures
7237 K** with R/G/B gains at neutral 50/50/50: a ~730 K factory error with the entire
correction range still unused.

**Correction to a figure quoted in §15.3.** The Δu'v' of 0.0109 in §14.6.1 is the LG's
distance from **D65**, not from the MacBook. The gap that actually matters here, LG to the
Mac's measured white, is **Δu'v' 0.0163**. Larger than advertised, and the reason is that
the MacBook's own white sits 0.0056 from D65 on the opposite side.

Solved against the session data, the gains that land the LG on the MacBook's measured
white:

| | value |
|---|---|
| from | 0.3037, 0.3117 (7237 K) |
| to | 0.3149, 0.3383 (6330 K) |
| gains | **R 48, G 50, B 45** (from 50/50/50) |
| predicted residual | Δu'v' 0.000000 |

Green stays at neutral and red and blue come down, because the LG's white is both colder
*and* slightly magenta (y 0.3117 against 0.3383). Gains attenuate only on this class of
panel, so the solution is normalised to leave the strongest channel alone.

The predicted zero is arithmetic, not a promise. It says the model is self-consistent; the
meter decides. `tools/calibrate-white.py` closes the loop: measure, solve, write gains,
measure again. It iterates rather than computing once because nothing published says how
this panel maps a gain value onto emitted light, so the first step assumes the gain acts
before the ~2.2 transfer curve and each pass corrects what the last got wrong. A bad
exponent costs an iteration, not accuracy.

**Brightness stands unresolved by choice.** The LG runs 103.2 cd/m² against the MacBook's
69.8, a 48% difference, and the operator has twice declined to change it on the grounds
that brightness is not colour. That is correct in isolation. It stops being correct in the
Moonlight configuration of §16.1, where both panels are in view simultaneously and the
luminance difference is part of what reads as "off". One `ddcutil setvcp 10 22` and one
confirming reading whenever it is wanted.

### §16.6 State, and what is left

**Live now:**

- Clamp **ON**. `my.desktop.niri.srgbClamp.enable = true`, matrix re-derived, host
  switched, `niri.service` pointing at the patched binary. **Not yet running** at the time
  of writing: niri's store path is baked into `ExecStart` and the unit `BindsTo`
  `graphical-session.target`, so restarting it would kill the session. The clamp goes live
  on the next login or reboot, not on switch.
- The born-dead-boot revive oneshot returns with the clamp
  (`niri-srgb-scanout-revive.service`, enabled), so §11.4's failure is covered again.
- `tools/calibrate-white.py`, new.

**Left, in order:**

1. **Log out or reboot, then judge green and yellow by eye.** The Moonlight session is now
   the reference and it is a good one: the same desktop, live, on a display measured to be
   accurate. Three outcomes and their meanings: better, and the derivation is right;
   still flat, and the magnitude is off; *more* saturated than before, and the matrix is
   inverted. The third would be visible immediately and should stop any measurement until
   fixed.
2. **White point.** `tools/calibrate-white.py`, meter on the glass, ~10 minutes.
3. **Re-measure and record** as §14.7 / §16.7 with the before/after.
4. **Brightness**, if wanted (above).
5. **Spectral correction** (§14.2b) still ungathered, and §15.3's Priority 0 window is
   still open only while the MacBook is here. Every absolute number in this document, and
   the red row of §16.2 most visibly, carries that error.

**§13's objection is untouched and still correct.** A single fixed CTM cannot keep
wide-gamut content wide while fixing sRGB content, and this matrix does not pretend
otherwise. What changed is the size of what it gives up: at 1.10× sRGB there is little
wide-gamut range to lose, and the clamp now removes a real ΔE 15.9 green error instead of
a fictional 3.3×-inflated one. `color-management-v1` in niri remains the correct
destination; this is a good intermediate, not a substitute.

## 17. The clamp verified live, and the white-point route closed (2026-08-18)

### §17.1 §16.6 step 1 failed first: the mode file, not the matrix

The reboot came and the eye test read **"absolutely zero change"** — because the clamp
was not on. `my.desktop.niri.srgbClamp.enable` installs the patched binary, but the
runtime mode comes from `~/.config/niri/srgb-clamp-mode`, which still held the `off`
written on 2026-08-12 when §13 parked the effort. §16's re-enable flipped the Nix option
and re-derived the matrix and never touched the file. The journal showed `applying mode
Off` on every apply. **The Nix option and the mode file are independent switches and
both must be on**; the file now says `clamp` and survives reboots, but any future
"clamp seems dead" starts by reading that file.

### §17.2 How it was proven live, cheapest first

1. **Journal**: `applying mode Clamp`, `CTM set`, `DEGAMMA Decode` after a
   `niri-srgb-scanout-revive` restart re-armed scanout.
2. **The CTM blob read straight off the DP-3 CRTC** (card2, CRTC 62) decodes to the
   §16.4 constants exactly, integer row sums exactly 2^32. (`DRM_IOCTL_MODE_GETPROPBLOB`
   needs no DRM master; the card number still drifts across boots.)
3. **The `ctm-swap` probe**: the per-stage probe modes built into the patch turned out
   to be the decisive diagnostic. Swap mode visibly exchanged the channels at scanout —
   proof the CTM path reaches glass, independent of any subtle judgment.

### §17.3 Why eyes kept saying "no change" anyway

Three compounding reasons, all now measured:

- **The night light hides most of it.** The forced 3100 K ramp multiplies the channels
  after the CTM (LUT max measured R 1.00 / G 0.71 / B 0.41), so the small red and blue
  the clamp adds to tame green are partly thrown away — under night light the on/off
  green delta shrinks to Δxy ≈ 0.014, at the edge of perception. Meter A/B under night
  light: off (0.3027, 0.6347) → on (0.3095, 0.6209), exactly the mixture math's
  prediction.
- **Saturated green is where human discrimination is worst** (largest MacAdam
  ellipses), and an A/B separated by a 2-second modeset blink is not a side-by-side.
- **Anything that samples pixels sees nothing by design.** Screenshots, color pickers,
  and the Sunshine/Moonlight stream read the framebuffer *before* the KMS color
  pipeline. Only the glass shows the clamp. A capture-based check reporting "no change"
  is the clamp working.

### §17.4 The clamp measured: mean ΔE00 2.06 → 1.26

Night light off, clean panel state, full 43-patch session
(`measurements/2026-08-18/lg-dp3/`, notes there):

| | clamp off (08-16) | clamp on (08-18) | MacBook reference |
|---|---|---|---|
| ColorChecker mean ΔE00 | 2.06 | **1.26** | 0.73 |
| max ΔE00 | 5.35 (orange) | 2.63 (orange) | 1.24 |
| patches over ΔE 2.0 | 10 / 24 | 4 / 24 | 0 / 24 |
| green primary d_xy | 0.0365 | 0.0104 | — |
| white (untouched by design) | 103.2 cd/m², 7237 K | 101.9 cd/m², 7253 K | 69.8 cd/m², 6331 K |

Grays: gamma tracks 2.06–2.22 with Δu'v' to white ≤ 0.002 from 20 % up — the
DEGAMMA → CTM → GAMMA pipeline does not disturb neutrals, on hardware, matching §16.4's
integer-row-sum construction. White identical clamp on/off to the last digit.

### §17.5 The residual, explained: sRGB OETF vs the panel's 2.2

Green landed at (0.3003, 0.6107) against spec (0.300, 0.600) — x exact, y 0.011 high,
error cut from ΔE ≈ 15.9 to ≈ 4–5, not the ~0 §16.4 promised. The gap is structural:
the pipeline re-encodes with the **sRGB OETF** but the panel decodes with its measured
**~2.2 power** curve. Those two curves diverge most at small values — exactly where the
CTM's off-diagonal red/blue contributions live — so the panel emits ~15 % less of the
added red and blue than the matrix intended (encode_sRGB(0.029)^2.2 = 0.024, not
0.029). Mixture math with that mismatch predicts y = 0.608; the meter read 0.611.
Cyan (d_xy 0.024) and magenta (0.019) show the same signature, two strong channels
plus one starved small one.

The fix, if wanted: build GAMMA_LUT (and DEGAMMA's inverse role) from the measured
panel response instead of the sRGB curve — a patch change and niri rebuild, worth ~half
the remaining primary error. Not done tonight; recorded as the next matrix-side lever.

### §17.6 The white point route is closed at the panel: DDC color writes don't commit

§16.5's plan — gains over DDC, `calibrate-white.py` — **cannot work on this panel.**
Established tonight:

- Writes to `0x14` (preset), `0x16/18/1a` (gains), and `0x15` (picture mode, current
  value 0x0e) all fail `DDCRC_VERIFY` and commit nothing, with or without
  `--noverify`, in every advertised picture mode value. Brightness (`0x10`) commits
  normally. Reading was always fine, which is why §14.6.4's "the OSD is scriptable"
  survived until the first write.
- **Worse than refusing, a failed color write corrupts the panel**: it enters a
  transient state +9 % brighter and ~800 K warmer (measured 112.7 cd/m², 6486 K),
  reports every VCP at nominal, and only a full modeset clears it. `calibrate-white.py`
  measured its own pass-1 artifact and solved from garbage; the first 43-patch run of
  the evening silently happened inside this state
  (`10-srgb-patches-ddc-artifact-state.txt`). **Any measurement that follows a failed
  DDC write is invalid until a modeset.** The artifact state ironically sits near D65
  (Δu'v' 0.0046) — a better white than the panel's real 6500 K preset — but it is
  volatile and unreachable on purpose.

Remaining white-point options: **(a)** set gains by hand in the OSD, meter-verified —
one-time button pressing, keeps the §16.5 architecture, gains persist in the panel;
**(b)** fold per-channel scales into the CTM rows (give up exact 2^32 row sums, spend
signal headroom, desktop-only) — scriptable forever but needs a rebuild and costs the
grays-bit-exact property. With the MacBook leaving, (b)'s "desktop-only" limitation
stops mattering; with (a), nothing rebuilds. Undecided at time of writing.

### §17.7 State after tonight

- Clamp **live and verified on glass**, mode file `clamp`, measured at mean ΔE00 1.26.
- Night light restored to 3100 K forced.
- White point: **route (b) chosen and shipped the same night — §17.8.**
- Spectral correction (§14.2b): still ungathered, still the cap on every absolute
  number here.
- `calibrate-white.py` as shipped is unusable on this panel (§17.6); do not re-run it
  expecting a calibration.

### §17.8 White folded into the CTM (route b, shipped 2026-08-18)

The operator's call, and the reasoning is §16.1's own: the MacBook drives this same LG
and looks right because macOS corrects for the display in software — so the panel does
not need its buttons pressed for the desktop to do the same. With the DDC route closed
(§17.6) and the Mac leaving (killing the applies-to-other-inputs argument for panel
gains), the CTM is where the white point lives now.

**Derivation.** `solve_scales` from `calibrate-white.py` (same code, same measured
primaries), fed tonight's clean-state white (0.3036, 0.3113) and targeting the Mac's
measured white (0.3149, 0.3383): per-channel linear scales **R 0.930843 / G 1.0 /
B 0.788525**, G untouched as the strongest channel. New CTM = diag(scales) · M_§16.4;
predicted white lands exactly on target, luminance −3.4 % (101.9 → ~98.4 cd/m², toward
the Mac's 69.8, the right direction). Grays now track the *target* white at every level
instead of passing through: that is the point, not a side effect. The exact-2^32 row
sums are gone by design; row i is forced to exactly round(scale_i · 2^32) in integer
fixed point, so the neutral axis stays exactly proportional.

Constants as shipped (row-major S31.32 sign-magnitude, entry [3] negative, G row
unchanged from §16.4):

```
0xe6b2a4b3,          0x06ebe843,  0x00ad2d1d,
0x8000000001bee132,  0x10181d568, 0x003d0bca,
0x02621bc2,          0x08ce9492,  0xbeac15eb,
```

**Verification before shipping** (§16.4's protocol): every new entry is exactly
scale_i × the old integer (ratio-checked), integer row sums forced and asserted; in the
built binary all 9 new constants present as little-endian u64 and the 6 old-only ones
absent, with the search method itself validated against a constant known to exist (the
SWAP matrix's 2^32) — the §16.4 trap, avoided by generating patterns with `struct.pack`
rather than by hand.

**Known and accepted:**

- The OETF mismatch (§17.5) bites the white scales too, but at mid-scale values the
  sRGB-vs-2.2 divergence is ~1 %, predicted residual Δu'v' ≲ 0.002 — inside
  `calibrate-white.py`'s own tolerance. Measure after relogin; iterate the scales once
  if the meter disagrees.
- Wide-gamut headroom above the scaled rows is spent; at 1.10× sRGB there was little
  to spend (§16.6's argument, unchanged).
- **Not yet measured on glass at the time of writing**: the switch landed, but niri's
  store path is baked into `ExecStart` (§16.6), so the white-corrected matrix goes
  live at the next login/reboot. First post-relogin check: white should read
  (0.3149, 0.3383) ± the OETF residual at ~98 cd/m², and grays should hold that
  chromaticity down the ramp.

---

## 18. The corrected meter closes the loop (2026-08-20)

The missing spectral correction (§14.2b) was the cap on every absolute number in this
document. It was lifted tonight, and the corrected meter delivered three verdicts in
one session (`measurements/2026-08-20/lg-dp3/`, conditions in its NOTES.md): the white
fold works, the §17.8 target itself was the wrong number, and the clamp now measures
**mean ΔE00 1.13 with nothing over 2.0**.

### §18.1 Spectral corrections: sourced, clustered, credible

The community database's app endpoint answers scripted queries with a DisplayCAL
user agent (runbook §0a has the recipe — the "browser only" claim is now amended).
Six same-model-class CCSS files (27UP850N / 27UP850 / 27UN880, i1 Pro 2 and
ColorMunki references, different contributors) were read against one unchanged panel
state. They agree to **0.0011 in x and 0.0009 in y** — independent contributors
converging is what credibility looks like here. `lg-27up850n-w-i1-pro-2.ccss`
(mid-cluster, exact model, spectrometer reference) is the session correction and is
committed beside the readings. Generic-vs-cluster on identical hardware:
(−0.0027, +0.0042) in xy — the §14.2b meter error, now measured rather than feared.

### §18.2 White verdict: on D65, and the §17.8 target is retired

With the correction loaded, the white-folded CTM measures **(0.3155, 0.3308),
6344 K, 100.7 cd/m², Δu'v' 0.0019 from D65** — spot reads and the in-run white agree.
The literal §17.8 target (0.3149, 0.3383) reads −0.007 away in y, and chasing it
would be a mistake: that number is the Mac's white through an *uncorrected* meter on
a mini-LED panel — a different panel class, where the runbook's "errors do not
cancel" warning lands exactly. The corrected meter says this panel's white now sits
on the sRGB spec white to within the correction cluster's own spread.

**White is done. Do not iterate the CTM scales toward (0.3149, 0.3383).** The §17.8
"iterate once if the meter disagrees" instruction is void — the meter that disagreed
was the uncorrected one.

### §18.3 The clamp measured with a corrected meter: mean ΔE00 1.13

Full 43-patch session, clamp + white fold, night light off:

| | 08-16 clamp off | 08-18 clamp on | **08-20 clamp+fold, corrected** | Mac reference |
|---|---|---|---|---|
| ColorChecker mean ΔE00 | 2.06 | 1.26 | **1.13** | 0.73 |
| max ΔE00 | 5.35 | 2.63 | **1.89** (green) | 1.24 |
| patches over ΔE 2.0 | 10 / 24 | 4 / 24 | **0 / 24** | 0 / 24 |
| white Δu'v' vs D65 | — | — | **0.0019** | — |

Cross-session caveat: the 08-18 column is an uncorrected meter, so the 1.26 → 1.13
step mixes the white fold and the correction. The comparison that is clean is
against spec: gamma tracks 2.05–2.24, neutral drift ≤ 0.0035 above 10 %,
repeatability 0.03 %, and every patch sits under the 2.0 line the Mac also clears.

The residual is §17.5's signature, unmoved: green primary d_xy 0.0152 (y 0.6144 vs
0.600), yellow 0.0095, CC14 green the worst patch at 1.89. The one remaining lever
is the §17.5 fix — GAMMA/DEGAMMA built from the measured panel response instead of
the sRGB curve. That is a patch change plus rebuild plus relogin, deliberately not
done tonight (no-restart day), and it is optional: the panel now renders sRGB with
nothing a side-by-side against spec flags above threshold.

### §18.4 Tooling fixed and extended along the way

- **`meter.py` teardown bug, found the hard way:** `close()` raced spotread's exit
  (single `WNOHANG`, master pty fd never closed), so a still-dying spotread kept the
  i1d3's USB interface claimed and the *third* session in any process failed
  `Claiming USB port ... after detach with -1`. `close()` now reaps with a deadline,
  kills on timeout, and closes the fd. Two sessions per process was the old ceiling;
  the comparison ran four back-to-back after the fix.
- **`--ccss` plumbed through** `meter.py` / `measure-server.py` / `measure-paced.py` /
  `run-lg-session.py` (spotread `-X`, replacing `-y`).

### §18.5 State after tonight

- Clamp + white fold live, measured mean ΔE00 **1.13**, max **1.89**, white on D65
  (Δu'v' 0.0019), under a credible spectral correction that is now part of the
  session record.
- Night light restored to enabled + forced 3100 K after the session. While it is
  forced, everything above is invisible by design (§17.3) — judging color with it on
  is the one mistake left available.
- **Brightness pinned the same evening: 32 → 20/100 = 74.4 cd/m², the operator's
  chosen default** (closed loop over VCP `0x10`, the writable one). The Mac's 69.8 was
  tried first (18/100 = 69.9) and raised on preference; the target was 75 and the
  panel's steps are ~2.5 cd/m² here (21 = 77.4), so 20 is the closest step.
  Chromaticity held to 0.001 throughout. §14.6.4 item 2 closes. The 43-patch readings
  above were taken at 32/100; the setting lives in the panel, not in Nix, and the OSD
  or `ddcutil setvcp 10 <v>` moves it (measured points: 18=69.9, 20=74.4, 21=77.4,
  32=100.9).
- Open, optional: the §17.5 measured-response LUTs, worth roughly half the remaining
  green/yellow residual, at the cost of a rebuild and relogin.
- The compositor question (Hyprland / Omarchy / KDE, and whether the tiling should
  move) was researched and decided the same day:
  [`2026-08-20_compositor-color-landscape.md`](./2026-08-20_compositor-color-landscape.md)
  — stay on niri, with the three reopen conditions recorded there.

### §18.6 The lived warmth, derived (2026-08-20, same evening)

The operator's actual reference was never the Mac's clean state — it was the Mac as
lived with: True Tone on (Night Shift too, unmeasured). The 05-truetone run captured that
white at **(0.3430, 0.3614), ~5100 K, 63.9 cd/m²**, so the night light — the layer that
plays True Tone's role here — was retuned to land the composite white (calibrated base
+ ramp) on it, closed-loop through the live ramp: wlsunset input 5100 read x +0.0087,
5600 read −0.0071, **5376 read (0.3429, 0.3569) at 65.7 cd/m²** — x exact, y −0.0045
(True Tone's white sits slightly greener than wlsunset's temperature curve reaches),
Δu'v' ≈ 0.003 total, luminance within 3 %. Two lessons for the record: **wlsunset's
Kelvin is an input knob, not the panel's output CCT** (5376 in ≈ 5100 out on this
base), and the Night Shift share of the lived warmth is unmeasured — if the desktop still
reads cooler than memory, warm from 5376 by preference, and note it beside the number.

Persisted declaratively: `noctalia-nightlight.nix` (which reseeds the value at every
login) and the GNOME dconf equivalent both moved 3100 → 5376, with the derivation in
the module header. The old 3100 was never derived from anything.

**Superseded within the hour: Night Shift measured, final answer 3144.** The 05 run was
True Tone only, and the operator's actual evenings also ran Night Shift. Sensor on the Mac
in its real lived state (True Tone + Night Shift, normal evening): generic `-y l` read
(0.4507, 0.4176) at 41.6 cd/m²; with an Apple mini-LED CCSS from the same database
("MacBook Pro 14 inch M1 2021 - Mini Led", ColorMunki reference) —
**(0.4557, 0.4108), ~2760 K, 41.8 cd/m²**. Night Shift dominates the lived warmth; 5376 had
matched only the True Tone half. Retuned through the live ramp: input 3000 read
x +0.0108, 3300 read −0.0116, **3144 read (0.4552, 0.4180) at 41.1 cd/m²** — x
−0.0005, luminance −2 %, y +0.0072 (wlsunset's locus runs slightly greener than
Night Shift's at this depth; not reachable by the temperature knob). Two notes worth the
ink: the deep ramp attenuates the pinned 74.4 cd/m² base to the Mac's lived ~42
essentially for free, so the brightness pin needed no change — and the operator's
years-old eyeballed 3100 landed 44 K from the instrument's answer. Both modules moved
5376 → 3144 the same evening; the lived-state Mac captures are in
`measurements/2026-08-20/` alongside the LG session.

### §18.7 The exact lived white: wlsunset retired (2026-08-21, after midnight)

The 3144 match was x-exact but sat y +0.0072 green, and the operator saw it
immediately in a side-by-side of the two whites. That residual is structural to
wlsunset: a temperature dial moves along one fixed curve, and the miss was
perpendicular to it (tint). No Kelvin value can fix a tint error.

So the dial is gone. `tools/gamma-hold.c` (~150 lines, zwlr-gamma-control-v1, the
same protocol wlsunset used, so they are mutually exclusive) holds explicit
per-channel multipliers on every output — two axes instead of one. Derivation:
light-domain scales solved from the §18 measured primaries gave encoded multipliers
(1.0, 0.689, 0.378), predicted on-target; the glass read +0.014 off (the encoded→
light exponent through DEGAMMA→CTM→GAMMA is not a clean 2.2), and a meter loop
refined it in three steps to **R 1.0000 / G 0.7013 / B 0.4337**:

| | x | y | Y cd/m² |
|---|---|---|---|
| Mac lived (TT + Night Shift) | 0.4557 | 0.4108 | 41.8 |
| LG composite, final | **0.4553** | **0.4102** | 40.1 |

Δxy ≤ 0.0006 on both axes — meter-noise exact, tint included. Cross-checked
same-minute at the end of the night, one instrument moved between the two panels
(`12-lived-white-crosscheck.txt` / `macbook/02-lived-white-crosscheck.txt`): LG
(0.4551, 0.4104) 41.7, Mac (0.4552, 0.4107) 42.1 — Δ(0.0001, 0.0003), ΔY 1 %. Luminance −4 %
(red has no headroom above 1.0; the fix, if ever wanted, is the brightness pin
20 → 21, which computes to ~41.6). Loop readings:
`measurements/2026-08-20/lg-dp3/11-lived-white-exact.txt`. One methodological
lesson for the record: the first refinement pass multiplied the white-balance
coefficients into the corrected scales (they only build the contribution matrix),
which diverged to a green screen in one step — a solver that feeds back on glass
needs a best-point restore and a divergence guard, which the loop now has.

**Runtime state, and what a relogin does:** the multipliers are held by a transient
user unit (`gamma-lived`) running a session-built binary, and Noctalia's night light
is disabled (`enabled=false`) so wlsunset stays away. None of this survives a
relogin: `noctalia-nightlight.nix` still seeds forced-3144 wlsunset at login, which
is the sane fallback (x-exact, the visible y tint back) until the real module lands.
**Logout-day work, now three items:** the §17.5 green LUTs, packaging `gamma-hold`
as a proper module with a user service, and retiring the wlsunset seed in
`noctalia-nightlight.nix` (its header now says so). Do not touch Noctalia's night
light UI while `gamma-lived` runs — two gamma clients per output cannot coexist.

**Brightness became mode-coupled (same night, on request):** the warm layer
transmits 53.9 % of base luminance, so no single OSD value matches the Mac in both
states — 69.9 × 0.539 = 37.7, not 41.8. The pair, both from tonight's measured
ladder: **warm mode (the 24/7 state) = OSD 21** (77.4 base → 41.7 on glass vs the
Mac's lived 41.8), **clean mode = OSD 18** (69.9 vs the Mac's clean 69.8). This
supersedes the single §18.5 pin at 20. Mode switch = stop/start `gamma-lived` plus
one `ddcutil setvcp 10 21|18` (brightness is the one safe DDC write); scripting
that pair into a single toggle joins the rebuild-day module. Chromaticity is
unaffected by the backlight level (held within 0.001 across 18–32 tonight), so
neither mode disturbs the calibration.

---

## 19. The measured-response LUTs, built (2026-08-22)

§17.5's lever, built and in the tree, waiting on one measurement session. The meter's
return date slipped to 20 days out, which reopens what §5 of the lived-white record
called the highest-value hour left in the sensor: this change can land
instrument-verified rather than by derivation alone.

**The headline is a correction.** §17.5 and §18.3 sold this as a gamut fix worth
"roughly half the remaining primary error." It is not. It is worth ~0.001 on the green
primary and nothing measurable on the ColorChecker. What it *is* worth is deep-shadow
neutrality, which no section of this document had looked at.

### §19.1 The panel is not a 2.2 power, and §17.5's 15 % came from assuming it was

§17.5 computed the starvation as `encode_sRGB(0.029)^2.2 = 0.024, not 0.029` — 15 %,
using a pure 2.2 exponent for the panel. The gray ramps say the panel is not that curve.
Fitted against the averaged ramp (`tools/derive-response.py`):

| model | RMS rel. error | worst |
|---|---|---|
| sRGB piecewise (what shipped) | 10.03 % | 29.60 % |
| pure power s^2.1107 | 6.81 % | 11.54 % |
| gain-offset-gamma, b=+0.0220 g=2.2846 | 1.81 % | 4.60 % |
| **measured knots, log-log monotone** | **0** | **0** |
| *(between-session spread — the floor)* | *0.64 %* | |

Neither analytic curve reaches the noise floor, so the measured points are carried
directly. Redone with the real curve, the starvation where the CTM's off-diagonals
actually land (linear 0.027 and 0.034 for sRGB green) is **5 % and 3 %, not 15 %**.

### §19.2 What the mismatch really costs: shadow neutrality

The G channel is untouched at every level — the shipped pipeline emits `P(s)` there and so
does the fix, exactly, because G's white scale is 1.0 and the two stages are inverses
either way. Total luminance is not quite untouched: restoring the deficient R and B lifts
Y by about 1 % at the darkest steps, falling to nothing by code 64.

The damage is in the *ratio* between channels, which is the white point. The CTM wants
R:G:B held at 0.9308 : 1 : 0.7885 at every level; the sRGB re-encode does not deliver that
low down:

| code | R error | B error |
|---|---|---|
| 8 | −7.4 % | −22.4 % |
| 16 | −4.5 % | −15.2 % |
| 24 | −2.7 % | −9.2 % |
| 32 | −1.8 % | −6.4 % |
| 48 | −0.7 % | −2.7 % |
| ≥64 | ≤0.3 % | ≤1.1 % |

Blue-deficient shadows, i.e. a warm cast that grows as the image darkens. The fix zeroes
every row by construction. **Caveat on the bottom two rows:** this panel's black floor is
0.1409 cd/m² against a 103.3 cd/m² white, so leakage equals signal at about code 11 and
the ratios below there describe light you cannot see past the leak. The honestly useful
range is roughly code 16–64. The lowest measured knot is code 26; below it the curve is
a power-law tail, the one extrapolation the data does not pin down.

### §19.3 What shipped

DEGAMMA = P and GAMMA = P⁻¹, both from `RESPONSE_KNOTS` in the patch — the mean of the
2026-08-16 (clamp off) and 2026-08-20 (corrected meter) gray ramps, monotone-cubic
interpolated in log-log. The CTM is **unchanged**: §16.4 derived it in linear light from
the measured primaries, which is independent of the curves carrying values in and out.

`~/.config/niri/srgb-clamp-response` selects the curve at runtime, read on every apply
exactly as `srgb-clamp-mode` is: missing or `measured` = the new default, `srgb` = the
curve that shipped before. That exists so the two can be compared **in one session on one
panel state**, which is the comparison §18.3 could not make (its 1.26 → 1.13 step mixed
the white fold and the meter correction across two sessions).

Three sessions' ramps agree to 0.0044 in normalized light and their fitted exponents to
0.0057 — grays really do pass the clamp untouched, which is what makes a clamp-on ramp a
valid measurement of the panel.

**A data-integrity flag found on the way:** the 2026-08-18 session's gray-100 % reading is
byte-identical to its white reading, in the spotread log too, 18 patches apart. That is
not possible at six significant figures with 0.08 % repeatability, so one of the two is a
stale readback and that session's NOTES' "repeatability 0.00 %" is an artifact, not a
result. It is corroboration here, never a source.

### §19.4 Verification before the session

- Rust and the Python reference agree to **0.00008 of one 16-bit LUT step** over a
  4096-point grid, in both directions.
- The built binary carries all ten log-domain knots and all ten Fritsch-Carlson slopes
  as little-endian f64, bit-identical to Python's independently computed values — LLVM
  folds the `ln()` preprocessing, so the raw knots are correctly *absent*. Search method
  validated against constants known present (sRGB's 1.055, 12.92) and one known absent,
  per §16.4's trap.
- Round trip `P⁻¹(P(s))` closes to 4.5e-13 over 4096 steps, so grays still pass through.
- Full system builds.

### §19.5 The warm layer is not disturbed — quantified, not assumed

`gamma-hold` writes a linear-in-index ramp, so the composition is
`GAMMA_LUT(x) = response.encode(x) · m[c]`: the curve decides where the multipliers land.
Its R/G/B were meter-fitted against the old curve, so the concern was real. It is small:
the multipliers act near full white where the two curves nearly agree (0.96896 vs 0.96839
at the R channel's operating point), giving a white shift of **d_xy 0.0002 and −0.06 %
luminance** — a third of the 0.0006 the Mac match was held to. **No re-fit is required.**
Verify it during the session because the meter is here, not because it is expected to move.

### §19.6 What the session must measure

A 43-patch ColorChecker run will show approximately nothing: every ColorChecker patch
sits above code 52, where both curves agree within 3 %. Running only that would read as
"the change did nothing."

The measurement that shows this change is a **fine low-end gray ramp, codes 8–64**,
checking Δu'v' from white per step, under `srgb-clamp-response` = `srgb` then `measured`,
in one session, one panel state, nothing else touched. That is `tools/patch-display.html`'s
new `shadow` set (`run-lg-session.py --sets shadow`), scored by `tools/analyze-shadow.py`,
which also diffs the two arms.

**Black-subtract the chromaticities, or this session will read as a failure.** Found on a
synthetic dry run of the analyzer before the real one: this panel's 0.1409 cd/m² leak is
*bluish*, and the shipped pipeline is blue-*deficient* in the signal at exactly these
codes. The two partly cancel, so raw composite Δu'v' makes the shipped curve look **better**
than the fix below code 32 while the emitted signal is in fact further off neutral.
Subtracting black measures the signal the pipeline controls; not subtracting it measures a
coincidence. `analyze-shadow.py` subtracts. This is §16.3's lesson — black-subtract before
judging a panel with a real black floor — moved from the tone axis to the color axis.

Prediction to falsify, black-subtracted: the `measured` arm holds neutral across the whole
ramp while the `srgb` arm drifts warm below code 48, reaching Δu'v' ≈ 0.016 by code 8. Total
Y should rise ~1 % at the darkest steps and be flat by code 64; anything else means
something other than the transfer curve moved.

Secondary, cheap while set up: green primary d_xy (predicted to improve ~0.001, i.e.
barely), the 43-patch run for the record, and one warm-layer white check against §19.5.

---

## 20. State at the 2026-08-23 restart (the resume point)

Written immediately before a reboot, so the next session can pick up without
re-deriving anything. **The meter is still connected** (`0765:5020`); the return date is
~19 days out from here. Nothing below has been measured on glass yet — §19's numbers are
all derivation and build-time verification.

### §20.1 Exactly what is where

| | Value |
|---|---|
| Generation | `nixos-2026-08-23_18h07m35s` (switched) |
| Booted generation | `nixos-2026-08-21_21h51m13s` — **older; the reboot closes this gap** |
| niri **running** | `xximias4n1jphg0f8w21x20yvmwcysqc` — pre-patch, started 2026-08-21 |
| niri **staged** | `y71qjs4vf806mw48590fpfsbsvhw74g2` — carries the measured-response LUTs |
| `~/.config/niri/srgb-clamp-mode` | `clamp` |
| `~/.config/niri/srgb-clamp-response` | **absent** = `measured`, the new default |
| `~/.config/niri/warm-layer` | `1.0000 0.7013 0.4337`, plus `HDMI-A-2 1.0 1.0 1.0` |
| Last commit | `1c49192` |

The two niri paths differ, and that is the whole point of this section: a
`nixos-rebuild switch` does **not** put a niri patch into the running session, because the
store path is baked into `ExecStart` and restarting the unit would kill the session. The
reboot is what makes §19 live for the first time.

### §20.2 First three things to check after the reboot

1. **Is the patched binary actually running?** Not "did it build" — read the binary:

   ```sh
   grep -qa srgb-clamp-response "$(readlink -f /proc/$(pgrep -x niri | head -1)/exe)" \
     && echo live || echo "still the old one"
   ```

2. **Did the boot come up dead at scanout?** §11.4: boots are born dead and read-back
   lies about it. `niri-srgb-scanout-revive.service` should have run and blinked each
   physical output; if colour looks untouched, check that unit before suspecting §19.

3. **Does the warm layer still hold?** `gamma-hold` is login-bound and the multipliers
   were fitted against the *old* curve. §19.5 predicts the shift is d_xy 0.0002 and
   −0.06 % luminance, i.e. invisible — but this is the first boot where that prediction
   is testable, and it is the one §19 claim that could surprise.

### §20.3 What is done, and the one thing that is not

Built, committed, verified at build time, **not yet measured**: the measured-response
LUTs (§19), the runtime curve switch, the `shadow` patch set, `analyze-shadow.py`, and the
runner plumbing to drive it (capture runbook §6 has the procedure).

The pre-flight found four separate breaks in that plumbing that would each have fired *at
the meter, with the sensor connected and the session set up* — both drivers rejecting the
set name, no name list for it, the page reporting sizes for two sets only, and every
non-P3 set writing over `00-srgb-patches.txt`. All fixed in `7d3ca24`, and the page,
driver and analyzer are now checked against one patch order. **Worth generalising: a new
patch set is not runnable until the whole chain has been exercised end to end, and the
place that failure surfaces is the most expensive place in this project.**

Outstanding: **the two-arm shadow session.** That is the only remaining task in this
subsystem, it needs the meter, and §19.6 says what it must show and why the 43-patch set
cannot show it.

*(Run the same afternoon. §21 has the result, and a fifth break in the runner chain that
this pre-flight did not catch.)*

---

## 21. The shadow session, measured (2026-08-23)

§19's LUTs went live at the 14:09 reboot and were measured the same afternoon. **The
prediction in §19.6 holds.** Both arms ran in one sitting on one panel state, switched
only by `~/.config/niri/srgb-clamp-response` and a `niri msg output DP-3 off/on` modeset,
with each switch confirmed in the journal (`applying mode Clamp, response Srgb` /
`Measured`) before the meter ran. Conditions and raw readings:
`measurements/2026-08-23/lg-dp3/`.

Everything below is black-subtracted, per §19.6.

### §21.1 The clean arms: the fix does what it was built to do

Δu'v' from the run's own white, warm layer released, brightness 32/100:

| code | `srgb` (shipped before) | `measured` (the fix) | improvement | Y ratio |
|---|---|---|---|---|
| 8 | 0.0097 | 0.0071 | +0.0026 | 0.905 |
| 12 | 0.0120 | 0.0023 | +0.0097 | 0.998 |
| 16 | 0.0113 | 0.0017 | +0.0097 | 1.004 |
| 20 | 0.0097 | 0.0015 | +0.0082 | 1.001 |
| 24 | 0.0083 | 0.0023 | +0.0060 | 1.006 |
| 28 | 0.0075 | 0.0018 | +0.0057 | 1.003 |
| 32 | 0.0069 | 0.0017 | +0.0052 | 1.006 |
| 40 | 0.0034 | 0.0011 | +0.0023 | 1.006 |
| 48 | 0.0023 | 0.0007 | +0.0017 | 1.000 |
| 56 | 0.0030 | 0.0019 | +0.0010 | 1.000 |
| 64 | 0.0038 | 0.0036 | +0.0002 | 1.000 |

**10 of 11 steps improved and none got worse.** The `measured` arm holds 0.0007–0.0023
across codes 12–56 — flat, which is the whole claim. The `srgb` arm peaks at 0.0120 at
code 12 rather than the ≈0.016 §19.2 extrapolated, so the effect is real and about 25 %
smaller than predicted. White drifted 0.13 % between the arms, so the comparison is
sound.

Luminance behaved as §19.2 said: +0.1 to +0.6 % through the ramp, flat by code 64. The
predicted ~1 % at the darkest steps did not materialise, and **code 8 is the one place
the two arms diverge oddly** (Y ratio 0.905). Code 8 is below both honest limits at once:
it is at the panel's 0.137 cd/m² leak, and it is below the lowest measured knot at code
26, where the curve is the power-law tail §19.2 flagged as the one extrapolation the data
does not pin down. Two unpinned things meeting is not a finding. Codes 12–64 are the
result.

### §21.2 The 43-patch run says nothing, exactly as designed

Mean ΔE00 **1.12**, max **1.77** (CC04 foliage), **0 of 24 over 2.0**, against
2026-08-20's 1.13 / 1.89 / 0. Green primary d_xy 0.0148 against 0.0152. White in-run
(0.3167, 0.3332), 6268 K, gamma 2.04–2.25, contrast 699:1.

That is the point of §19.6's warning: run only this set and the session reads as "the
change did nothing", when what it actually shows is that the change costs nothing where
the ColorChecker lives. **The ~0.001 green improvement §19 promised is 0.0004 — real,
and below anything that matters.**

### §21.3 The warm layer is undisturbed, and the lived white still matches

§19.5 predicted the curve swap would move the warm white by d_xy 0.0002 and −0.06 %
luminance. Measured, same sitting, warm layer re-enabled at R 1.0000 / G 0.7013 /
B 0.4337:

| curve | Y cd/m² | x | y |
|---|---|---|---|
| `srgb` | 52.577 | 0.4557 | 0.4111 |
| `measured` | 52.576 | 0.4558 | 0.4112 |

**d_xy 0.0001 and 0.0002 % luminance.** No re-fit, as §19.5 said, and now measured rather
than derived.

And the lived state end to end — warm layer on, brightness 21, `measured` — lands at
**(0.4556, 0.4112)** against the Mac's lived TT+Night Shift white **(0.4557, 0.4108)** recorded
in `2026-08-21_lived-white-match.md`. Three days and a transfer-curve change later, the
match is 0.0001 in x and 0.0004 in y.

### §21.4 New: the warm layer's tint is level-dependent

Not caused by this change, not fixed by it, and never measured before because no session
had put a fine ramp under the warm layer. With `gamma-hold` holding the lived white, the
gray ramp does **not** hold that white as it darkens — it drifts back toward neutral:

| code | Δu'v' from the lived white | signal ÷ leak |
|---|---|---|
| 64 | 0.0086 | 20.6 |
| 56 | 0.0107 | 15.6 |
| 48 | 0.0123 | 11.3 |
| 40 | 0.0124 | 7.7 |
| 32 | 0.0118 | 4.9 |
| 24 | 0.0173 | 3.0 |
| 16 | 0.0249 | 1.7 |

The two warm arms agree to 0.001, so **this is a property of the warm layer and not of
either transfer curve.** Trust it from code 32 up; below that the signal is under twice
the panel's black leak.

The mechanism is arithmetic, not speculation. `gamma-hold` multiplies the **encoded**
signal, so the light that comes out is `P(m·P⁻¹(scale·P(s)))`. Sandwiching a multiply
between two non-power curves gives a gain that depends on the level; only a pure power
would make it constant, and §19.1 is the section that established this panel is not one.
Computing that expression from the shipped knots and the 2026-08-16 native primaries
predicts G and B running ~7 % and ~13 % hot relative to white in the shadows, i.e.
Δu'v' 0.0076 at code 64 against the 0.0086 measured. Right sign, right size, and it goes
to zero at white by construction — which is why every white measurement in this project
missed it.

**The fix, if it is ever worth making:** apply the multipliers in linear light —
`GAMMA_LUT(x) = encode(m·decode(x))` instead of `encode(x)·m` — which makes the emitted
ratio exactly `m·scale` at every level. The compositor now carries the measured response,
so both directions are already available where the ramp is written; the multipliers would
need re-fitting once at white. Worth roughly 0.012 Δu'v' in midtones-down under a heavy
warm cast, against a lived white that is currently matched to 0.0004. **Not obviously
worth it, and explicitly not started.**

### §21.5 The panel has drifted 5 % in three days

White reads **95.6 cd/m² at 32/100** against **100.9 on 2026-08-20**, same OSD settings,
same correction, same clean state. White chromaticity moved with it: (0.3167, 0.3332)
against (0.3155, 0.3308), Δu'v' 0.0011 — 0.0030 from D65 where 08-20 read 0.0019.

The consequence is in the mode coupling: the lived warm state measures **40.4 cd/m²**
where §19's brightness ladder was set to land 41.7. Three percent, below noticing, and
not worth a write. It is recorded because **the ladder in §19 (18=69.9, 20=74.4,
21=77.4, 32=100.9) is no longer exactly true**, and a future session that assumes those
numbers rather than measuring them will be a few percent out.

### §21.6 A fifth break in the runner chain, found by not trusting it

§20.3 listed four breaks that would each have fired at the meter. Here is the fifth, and
it is the same shape: `run-lg-session.py` turns off **Noctalia's night light** to clear
the gamma ramps, but since 2026-08-21 the engine holding them is `gamma-hold`, which the
script has never heard of. Its "night light off" step succeeds, reports success, and
leaves the warm layer running — so every clean reading would have characterised the warm
layer instead of the panel, with nothing in the output saying so.

Released by hand this session. The script now checks and releases it itself, and restores
it on the way out including on Ctrl-C, the same contract it already had for the night
light. **Generalising once more: the preflight has to check the thing that is true today,
not the thing that was true when the script was written.** Both previous rounds of this
were found by reading the chain rather than by running it.

### §21.7 What is left

Nothing in this subsystem needs the meter. The measured-response LUTs are shipped, live,
and now verified on glass; white is done and matched; the clamp is at its
matrix-architecture ceiling and per-surface P3 correctness still waits on Wayland
`color-management-v1`, which §18's landscape survey put no earlier than ~2027 for niri.

The two open items are both optional and both small: the linear-light warm layer in
§21.4, and re-measuring the brightness ladder in §21.5. The meter is here for another
~19 days if either becomes interesting.

*(Wrong, within the hour. That was true of the work §21 had scoped and false about the
project: the user reported the greens still looked off, and §22 found why. Read §22.)*

---

## 22. Why green is still off: the panel fights the correction (2026-08-23)

> **Read §23 first if you are here for a number.** The ~50 % suppression this section
> measures turned out to be a **picture-mode artifact**, not a property of the panel: in
> Custom mode it is about 16 %. The diagnosis below — that the loss is in the glass and
> not in the pipeline — holds exactly as written, and the control that proved it is still
> the strongest evidence in this document. Only the magnitude was specific to a monitor
> setting nobody had checked.

§21 closed the transfer curves and the user's verdict was still "not close, especially
the greens". That is not a disagreement with the instrument — green is the largest error
in the system by a factor of four, and the ColorChecker mean of 1.12 hides it because
every CC patch is low-saturation. The error lives at the saturated end, which is where
the eye was and which the 43-patch set does not probe.

Three runs the same afternoon, meter still on the glass, answer it. Same brightness
(32/100), same correction, warm layer released for all three.

### §22.1 The matrix was aimed with an uncorrected meter

`40-clamp-off-primaries.txt`: the panel with nothing in the path, so full-field primaries
are drive 1.0 and no transfer curve is involved. Against the 2026-08-16 primaries the
§16.4 matrix was derived from — measured four days before the ccss existed:

| | corrected (today) | 08-16 uncorrected | d_xy |
|---|---|---|---|
| R | 0.6524, 0.3326 | 0.6494, 0.3409 | **0.0088** |
| G | 0.3062, 0.6371 | 0.3027, 0.6364 | 0.0036 |
| B | 0.1489, 0.0581 | 0.1492, 0.0592 | 0.0011 |

So §16.2 was right that the meter error lands on the saturated primaries, and it is
**red** that carries most of it, not green. Re-deriving on today's numbers
would take rendered red from d_xy 0.0037 to 0.0007 and green from 0.0079 to 0.0016 *in
an additive model*, and it also removes a defect nobody had noticed:

> **Corrected on review:** those two figures came from `analyze-native.py`'s own
> re-derivation, which normalised rows instead of scaling both sides onto the panel's
> measured white — a construction that does **not** reproduce the shipped constants. The
> magnitudes stand, the matrix behind them does not. The derivation now lives only in
> `derive-matrix.py`, which refuses to derive until it has reproduced what shipped, and
> §23.4's numbers come from that.
 **the shipped green row's diagonal is +1.005887**, over unity, so full-scale
green clips and the −0.0068 red subtraction the matrix wants there clips with it. No row
of the re-derived matrix exceeds 1.0.

### §22.2 The panel is additive — at full drive, which turns out not to be the question

White against the sum of the primaries: **d_xy 0.0009**, luminance 1.006. On that
evidence a 3×3 can be exact here and the architecture is not the limit.

That test only ever drives a channel to 0 or to full. It says nothing about a dim channel
beside a bright one, which is exactly what a gamut clamp is made of.

### §22.3 The pipeline delivers exactly what it asks for — and green still misses

Predicting the rendered primaries from the true panel and the known CTM, against the
clamp-on run:

| patch | predicted | measured | pred−meas |
|---|---|---|---|
| R | 0.6412, 0.3265 | 0.6418, 0.3266 | 0.0007 |
| **G** | **0.3047, 0.6064** | **0.3051, 0.6155** | **0.0092** |
| B | 0.1498, 0.0591 | 0.1497, 0.0594 | 0.0004 |
| W | 0.3174, 0.3346 | 0.3168, 0.3333 | 0.0015 |

Red, blue and white land on their own targets to 0.0015. Green misses by 0.0092, in the
direction of **too saturated** — the desaturating red and blue the matrix adds are not
arriving. Recovering the emitted channel values (`M⁻¹ · measured`) puts numbers on it:
the matrix asks for linear 0.0270 of red and 0.0344 of blue, and **68 % and 69 % of each
arrives**.

Which was baffling for one afternoon, because the same channels at the same levels
behave perfectly elsewhere: §21.1's gray ramp holds neutral to 0.002 Δu'v' across exactly
these codes, and it drives R and B to 0.0298 and 0.0252. Same channels, same levels,
correct light. The only difference in the green patch is that **green is at full scale
while red and blue are dim**.

### §22.4 The crosstalk set, and the answer

`tools/patch-display.html`'s new `crosstalk` set (`50-crosstalk.txt`,
`analyze-crosstalk.py`) measures each dim channel alone and again beside full green, so
subtraction gives its contribution in both states. Codes 47 and 53 are what the measured
response encodes the green row's off-diagonals to.

| channel | alone | beside G255 | ratio |
|---|---|---|---|
| R47 | Y 0.5923 | Y 0.2892 | **0.49** |
| B53 | Y 0.2925 | Y 0.1178 | **0.40** |

**A dim channel is worth roughly half as much light beside full green as it is on its
own.** The chromaticity of each contribution moves too — the recovered red reads
0.7125, 0.2821 beside green against 0.6494, 0.3324 alone, i.e. what arrives is not
simply less of the same light.

And the control that makes this conclusive: the set's last patch hands the panel, with
the clamp **off**, exactly the codes the clamp produces for sRGB green. It measures
**(0.3050, 0.6158)** against the clamp-on green's **(0.3051, 0.6155)** — **d_xy 0.0003**.

Two completely different paths, the same photons. **The CTM, the LUTs and the KMS
pipeline are exonerated: they deliver precisely what they were asked to deliver.** The
missing light is light the panel never made. (As a free side-effect this is the strongest
verification yet of §19's LUTs — the encode/decode round trip reproduces a hand-picked
code triple to 0.0003.)

### §22.5 What this means

The panel suppresses a small admixture in a near-primary field. The mechanism is not
identified yet and two candidates fit:

- **A saturation engine** in the scaler (LG's "6 Color", a picture-mode enhancement),
  which would push a nearly-pure green toward the primary by discarding the admixture.
- **Level-dependent processing keyed to average picture level** — dynamic contrast /
  DFC. The alone patches are dark frames and the pair patches are bright ones, so an
  APL-dependent transfer would produce this exact signature.

They are distinguishable by one more run, and both point at the same first move: **get
into the OSD and turn the enhancements off**. DDC cannot do it — §17.6 established that
every colour write on this panel fails and corrupts state until a modeset, and picture
mode `0x15` is one of them. This has to be the buttons on the monitor. The `crosstalk`
set is now built and verified end to end, so re-running it after an OSD change is a
sixty-second A/B: **the number to watch is the ratio going to 1.0.**

If it cannot be turned off, the residual is a property of the glass and the options are
to accept it, or to compensate the matrix for it — knowing a 3×3 cannot be
saturation-dependent, so buying green would cost accuracy in the mid-saturation greens
where the panel does not suppress. That trade is not obviously worth taking and should
not be taken blind.

**The correction to §21.7, which said nothing needs the meter: that was true of the work
§21 had scoped, and wrong about the project.** The user's report was the missing input,
and it was right.

### §22.6 Order of work from here

1. **OSD enhancements off**, then re-run `--sets crosstalk`. Cheapest, and it is the
   only step that can move the ~0.009 rather than the ~0.004.
2. **Re-derive the matrix** from §22.1's corrected primaries. Independent of 1, worth
   0.0030 on red, and it removes the over-unity green row. Costs a rebuild and a relogin,
   so it should ride with whatever 1 turns up rather than going first.
3. Only then, if anything is left: decide about compensating for suppression.

---

## 23. The panel was in the wrong picture mode, and everything gets rebuilt (2026-08-23)

§22 said the remaining green error was the panel's own and pointed at the OSD. It was, and
the fix was one setting: **Picture Mode → Custom.** Everything below follows from that.

### §23.1 What Custom mode changed

Measured at the same brightness (32), same settle, same correction, warm layer released
and clamp off in both — so the only difference is the monitor's picture mode:

| | before (VCP `0x15` = `0x0e`) | Custom (`0x0b`) |
|---|---|---|
| red beside full green | 0.49 | **0.84** |
| blue beside full green | 0.40 | **0.90** |
| suppression, per channel | 0.63 / 0.43 / 0.70 X,Y,Z | **0.83 / 0.84 / 0.84** |
| white | 98.7 cd/m² | **110.8** |
| black | 0.1348 | **0.1138** |
| contrast | 732:1 | **973:1** |
| white chromaticity | 0.3059, 0.3086 | 0.3167, 0.3188 |

The panel was discarding **half** the correction and distorting what it kept — the X, Y
and Z of the admixture were suppressed by different amounts, which is why §22.3's
back-solve could not be reconciled with the direct measurement. In Custom mode it
discards about 16 % and does so evenly, which a matrix can be derived against.

**The remaining 16 % is not a fault to keep hunting.** Every other item on §22.5's list
was tried and moved nothing.

### §23.2 The green error did not move, and that is the real lesson

Rendered green went 0.0166 → 0.0160. A fifty-percent improvement in the mechanism bought
nothing visible, because fixing the panel uncovered a second error that had been hiding
behind it: **the matrix is aimed at primaries measured on 2026-08-16 with an uncorrected
meter, against a panel that has since changed picture mode.** Both inputs were stale.

Worth keeping: *a large fault can mask a second one of similar size, and removing it
changes nothing until both are gone.* The instrument said the panel improved and the
screen looked identical, and both were true.

### §23.3 The construction, recovered and validated before use

`tools/derive-matrix.py` rebuilds the matrix from a clamp-off session. It refuses to
derive anything until it has reproduced the **shipped** constants from the 2026-08-16
readings, which is §16.4's discipline turned into a precondition rather than a habit.

That took three attempts, and the failures are the useful part. §16.4's one-line
`CTM = M_panel⁻¹ · M_sRGB` is not enough to reproduce it: normalising rows to sum 1, and
Bradford or von Kries adaptation from D65, all miss by 0.013 to 0.03 per element. What
reproduces it to **0.000001** is building *both* matrices from primaries scaled onto the
panel's own measured white — which is what §16.4's prose says and its formula does not.

**And one detail the doc never recorded: the shipped constants were derived from primaries
that were not black-subtracted.** Subtracting moves each element by about 0.004. The
rebuild subtracts, because the leak is an additive offset no linear matrix can undo and
the drives only control the signal above it, so this is a deliberate divergence from what
shipped rather than a discrepancy. It is recorded here because the next person to
reproduce these constants will otherwise chase it.

### §23.4 What is new

Derived from `61-clamp-off-after-osd.txt`, black-subtracted, corrected meter:

- **Primaries** R (0.6524, 0.3326), G (0.3062, 0.6364), B (0.1488, 0.0581).
- **White fold, solved rather than fitted** — with green pinned at 1.0 there is exactly
  one (sR, sB) landing white on D65: **R 0.881129 / G 1.0 / B 0.924822**, against the
  shipped 0.930843 / 1.0 / 0.788525. It lands white on (0.3127, 0.3290) exactly.
- **No row exceeds unity**, so §16.4's known-and-accepted green clip is gone: the shipped
  green diagonal was 1.005887 and clipped full-scale green along with the red subtraction
  the matrix wanted there.
- **New `RESPONSE_KNOTS`**, from the same session's gray ramp. Custom mode moved the
  transfer curve by up to **0.0142** against a between-session floor of 0.0044, so the
  §19 knots describe a panel that no longer exists.

Predicted against the measured panel, primaries and secondaries:

| | shipped matrix, with the loss | new matrix, **loss ignored** | new matrix, with the loss |
|---|---|---|---|
| mean d_xy | 0.0185 | 0.0011 | **0.0105** |
| green | 0.0123 | 0.0031 | **0.0063** |

The honest before/after is the **first against the third** — both include what the panel
discards. The middle column is what it would be if the panel delivered perfectly, and it
is close to tautological: the matrix is derived from the same panel measurement used to
predict with it, so of course it lands on spec.

**How much to trust the 0.0063.** Not to four figures. The same model, applied to the one
case we have actually measured — the shipped matrix in Custom mode — predicts 0.0123 where
the meter reads **0.0160**, so it carries about **0.004** of error. A scalar suppression
factor is an approximation: the light that does arrive is also slightly shifted in
chromaticity, not merely scaled. **Read the prediction as green landing somewhere around
0.006–0.010**, against 0.0160 today.

The secondaries in the third column are pessimistic for a different reason: the
suppression was measured for a *dim* channel beside a bright one, and cyan and magenta
drive their second channel near full, where it does not apply.

### §23.5 What a clear-eyes pass added

Four things the derivation above did not say, found by re-checking it from scratch rather
than re-reading it.

**The white point moves, and it will be obvious.** The running build lands white at
**(0.3277, 0.3467)** on the Custom-mode panel — its fold was fitted to a panel whose white
has since moved 0.0148, so the two errors compound. The new build lands on D65 exactly.
That is **d_xy 0.0232, Δu'v' 0.0119**, about three times a just-noticeable shift: the
screen goes from visibly warm-green to neutral at the relogin. Nothing is wrong; it is the
fix arriving all at once. The corollary is that the screen **right now** is materially off
white, so there is no reason to sit on the switch.

**The new matrix cannot clip, for any input.** Every one of the nine entries is
non-negative and every row sums to ≤ 1 (0.881129 / 1.0 / 0.924822), so no input in
[0,1]³ can drive a channel outside it. The shipped matrix clipped twice over — a negative
red-row entry that clipped to zero for saturated red, and a green row summing over unity
that clipped for green and cyan.

**And it holds the primaries' luminance far better**, which is the check that would have
caught a botched white fold. Emitted Y as a fraction of white, against the sRGB spec:

| | shipped, on the panel it was built for | shipped, on tonight's panel | new |
|---|---|---|---|
| red | −0.0018 | +0.0052 | **+0.0010** |
| green | +0.0066 | +0.0064 | **−0.0015** |
| blue | −0.0042 | −0.0110 | **+0.0005** |

**§16.4's explanation of the over-unity green row was incomplete.** It blamed the
luminance budget: the panel's green carries 69.3 % of white where sRGB's carries 71.5 %,
so green "cannot be reached at any drive level". That fraction is essentially unchanged
tonight (69.0 %), yet the new green diagonal is 0.9915. The driver was the white fold's
interaction with the panel white, not the budget alone.

**One check that came back clean and is worth having on record:** the calibration is
brightness-invariant across the range in use. Custom mode at OSD 50 (live readout) and at
OSD 32 (the capture everything is derived from) agree on rendered green to **0.0001** and
on white to **0.0005**, so nothing here is specific to the brightness it was measured at.

And one that is real but not a blocker: the response knots come from a **single** session,
where the shipped ones were the mean of two. Every knot change except code 102 is 3–15 %
against a 0.5–2 % session-to-session spread, so the changes are real and a single session
is adequate — but a second clamp-off ramp would halve the noise on them, and is four
minutes.

### §23.6 Verification, and what is still outstanding

Built and checked in the binary before switching: all nine new constants present as
little-endian u64, all nine old ones absent, the search validated against two
known-present controls and one known-absent, and all nine `ln(knot)` values present (the
raw knots are correctly absent — LLVM folds the log preprocessing, §19.4).

**Not yet done, and all of it needs the meter:**

1. **A verification session** once the new build is live. The predictions above are
   derivation, exactly as §19's were before §21 measured them.
2. **The warm layer must be re-fitted.** Its multipliers were meter-fitted against the old
   panel, and Custom mode moved white by 0.0148 and the transfer curve with it, so the
   lived-white match to the Mac no longer holds at those numbers.
3. **The brightness ladder is void.** 110.8 cd/m² at OSD 32 where §18 measured 100.9, on
   top of the 5 % drift §21.5 already recorded. Every cd/m² figure in this document
   predates Custom mode.

**Do not change anything on the monitor again without re-running this.** The whole
calibration is now specific to Custom mode, and nothing in software will notice if it
moves.

## 24. Measured: the re-derivation works, and green's residual is the crosstalk (2026-08-25)

The build from §23 went live at the 2026-08-25 relogin and was measured the same evening.
Conditions in `measurements/2026-08-25/lg-dp3/NOTES.md`; running niri
`bv66f7f8i1vrg2yw0km3rmvqaxvywpml`, confirmed by finding the nine `GAMUT` words in the
running binary rather than trusting the store path, clamp on, response `measured`, Custom
mode, brightness 32, warm layer released, same meter and same `.ccss` as 2026-08-23.

### §24.1 The prediction was written down first

§23 predicted from derivation; this session made that falsifiable before taking a reading.
`tools/predict-clamp.py` computes, from the clamp-off panel and the shipped matrix, where
each primary should land, and quotes green **twice**: once for a linear panel, once with
the measured crosstalk applied. The two are far enough apart that the measurement chooses
between them.

That mattered. Green landed **0.0003** from the crosstalk prediction and **0.0030** from
the linear one — 92 % of the way from ideal to the crosstalk bound. Had only the ideal
figure been predicted, a result 0.0030 away would have read as "close enough" instead of
as the answer to §22's open question.

### §24.2 Every primary improved, black-subtracted

| | 2026-08-23 | d_xy | 2026-08-25 | d_xy | predicted | d_xy |
|---|---|---|---|---|---|---|
| R | 0.6418, 0.3266 | 0.0038 | **0.6404, 0.3303** | **0.0005** | 0.6391, 0.3301 | 0.0009 |
| G | 0.3051, 0.6155 | 0.0163 | **0.3007, 0.6060** | **0.0061** | 0.3004, 0.6031 | 0.0031 |
| B | 0.1497, 0.0594 | 0.0006 | **0.1499, 0.0601** | **0.0002** | 0.1500, 0.0601 | 0.0001 |
| W | 0.3168, 0.3333 | 0.0059 | **0.3113, 0.3277** | **0.0020** | 0.3127, 0.3290 | 0.0000 |

Green **2.7x better**. Red and blue land better than predicted. White is 0.0020 off a fold
solved to hit D65 exactly, which is Δu'v' 0.0011 and inside a JND; the fold was solved
against the panel as measured two days earlier, and drift plus meter repeatability cover it.

ColorChecker mean ΔE00 **1.12 → 1.01**, max **1.77 → 1.42**, still 0 of 24 over 2.0.
Secondaries: cyan 0.0067 → 0.0024, yellow 0.0091 → 0.0032, magenta 0.0024 → 0.0034 (the one
number that moved the wrong way, and small enough to be run-to-run). Shadow set worst
Δu'v' **0.0071 → 0.0033**, mean 0.0023 → 0.0019. Contrast 699:1 → 930:1 and white 95.6 →
105.5 cd/m² at the same OSD 32, both of which are the picture-mode change rather than this
build.

### §24.3 What this settles, and what it hands to the next session

**Settled:** the matrix, the white fold and the response curve are correct for this panel
in Custom mode. Red, blue and white are at the noise floor. The over-unity green row is
gone.

**Handed on:** the green residual is the panel's channel crosstalk, measured, predicted and
now confirmed. The clamp must ask for more red and blue alongside full green than linear
algebra says, in the amount the crosstalk eats.

**§24.3.1 correction (same evening): "a 3x3 CTM cannot express it" is wrong, and §24.5
builds the 3x3 that does.** The reasoning behind that sentence was that crosstalk is
level-dependent and a matrix is not, so a fixed matrix cannot carry a correction that
applies at full green and not at white. The step it missed is that a matrix has somewhere
to put the difference: hold every row sum fixed and the boost cancels exactly at white,
where all three channels are full, while applying in full at green, where only the green
column is. The claim should have been the narrower one — a 3x3 cannot model the crosstalk,
which is still true, and is not the same as being unable to compensate it at the operating
points that matter.

Still outstanding from §23.6, neither touched here: the **warm layer** is back on at
R 1.0000 / G 0.7013 / B 0.4337, multipliers fitted to the old picture mode and old matrix,
and the **brightness ladder** still predates Custom mode — white at OSD 32 is 105.5 cd/m²
where §18 measured 100.9.

### §24.4 Three things that would have silently ruined this run

All three were live on the day and none of them announces itself.

1. **Chrome was uninstalled hours earlier** (`a386d41`), and the capture tools were the last
   thing pointing at it. They take any Chromium build now, Brave first, and the app_id check
   that confirms the right window was raised knows Brave's prefix.
2. **The session locked itself on idle mid-setup.** A locked niri answers `msg action` with
   rc 0 and does nothing, so the patch window can never be raised and the meter reads the
   lock screen — plausible numbers for a very dark panel. Preflight now refuses to start
   against a locked session, and a capture holds a logind inhibitor plus a pointer nudge for
   its whole duration, which `live-crosstalk.py` already did after losing six cycles to it.
3. **The preflight's clamp check had stopped meaning anything.** It read the *binary*, and
   since the patch is in every build the answer is always "present" — so it warned and
   asked, and both clamp-off runs on 2026-08-23 were taken by answering yes to a warning.
   It reads the mode file now, the run declares `--expect-clamp on|off`, and a mismatch is
   fatal.

And one that looks like a fault and is not: **the meter returns byte-identical readings for
an unchanging stimulus** — four warm-up whites agreeing to six decimals, 60 s apart. An i1d3
in refresh mode integrating a fixed number of periods against a static field is
deterministic. It is not stuck: the capture's first seven patches were seven distinct
values. But **repeatability measured from back-to-back identical patches will read 0.00 %
and mean nothing**; the 0.03 % quoted above is from two whites 18 patches apart.

## 25. The crosstalk folded into the matrix, built (2026-08-25)

Measured on the same evening as §24, with the meter still on the glass, and it corrects
§24.3's parting claim rather than following it.

### §25.1 The crosstalk set was being driven at the wrong levels

`XT_R` and `XT_B` — the codes the crosstalk set drives R and B at beside full green — were
frozen at 47 and 53, chosen for the matrix that shipped before the re-derivation. The
re-derived green row asks red for linear 0.0123 where the old one asked 0.0270, so **code 47
was measuring red at more than twice the level the clamp actually drives it at.** That is
why §24.1's crosstalk prediction was quoted as a bound.

They are derived now, from the shipped matrix and the shipped response curve:
`DEGAMMA(0,1,0)` is `(0,1,0)` in linear light, the CTM gives the green row, and
`GAMMA = P inverse` encodes it back to codes. They came out **35 and 65**. They have now
moved 47,53 → 35,65 → 39,67 across two matrix changes in a single day, which is the
argument for deriving them rather than choosing them once.

The page carries its own copy because it is JavaScript, so it reports them in `/hello` and
**the driver refuses to run the crosstalk set if the page and the matrix disagree**. That
guard fired on its own first change, exactly as intended.

### §25.2 On-level, the crosstalk is worse than it looked

At codes 35 and 65: **R x0.7881, B x0.9103**, against 0.8347 and 0.9045 at the old codes.
Red's crosstalk is worse at the lower drive the clamp now uses.

Two results from the same ten patches:

- **The pipeline is exonerated again, exactly.** Handing the panel the clamp's own output
  codes with the clamp **off** measures green at **0.3007, 0.6060** — the same four decimals
  as the clamp-on green measured an hour earlier. Two paths, the same photons, for the
  second matrix running.
- **The headroom is real.** Summing the three channels measured alone gives
  **0.3000, 0.6015**, d_xy 0.0015 from sRGB green, against the 0.0061 the panel actually
  renders. The whole difference is crosstalk.

### §25.3 A matrix can carry the correction after all

Divide the green column's off-diagonals by the ratios and the clamp asks for enough that
what *arrives* is what it intended. The objection is white, which has green at full too and
needs no compensation, so the boost would push white off D65.

`tools/derive-crosstalk-fix.py` scores the ways out against the panel:

| | R | G | B | W | C | M | Y | mean |
|---|---|---|---|---|---|---|---|---|
| leave (live now) | 0.0009 | **0.0062** | 0.0001 | 0.0000 | 0.0003 | 0.0004 | 0.0016 | 0.0014 |
| refold | 0.0009 | 0.0033 | 0.0001 | 0.0000 | 0.0001 | 0.0003 | 0.0000 | 0.0007 |
| **diagonal** | 0.0010 | **0.0031** | 0.0001 | 0.0000 | 0.0001 | 0.0003 | 0.0002 | **0.0007** |

**Diagonal**: boost the green column, and take the same amount off each row's own diagonal.
Every row sum is unchanged, so white and the gray ramp cannot move at all, while full green
— where only the green column contributes — gets the boost in full. Red and blue pay, and
the bill is 0.0009 → 0.0010 on red and nothing measurable on blue.

Refold (boost, then re-solve the white fold against the panel) converges to the same row
sums and within 0.0002 of the same answer, which is a useful check on both.

**Predicted: green 0.0062 → 0.0031, and nothing else worse.**

### §25.4 What is built, and what is unverified

Four elements change, and only four: `[0][0]`, `[0][1]`, `[2][1]`, `[2][2]`. The integer row
sums are forced to the **shipped** values rather than merely recomputed, so "white cannot
move" is exact to the LSB rather than an argument about floats.

    +0.862829  +0.015564  +0.002736     sum 0.881129
    +0.005644  +0.991530  +0.002825     sum 1.000000
    +0.009173  +0.050414  +0.865234     sum 0.924822

**Unverified, and stated because it is the weak point:**

1. **Cyan and yellow hold green at full and take the boost in full, and neither has had its
   crosstalk measured.** They are scored above with no crosstalk term, which is the
   optimistic case. Worked the other way — if the panel eats the boost there as it does
   beside green — both land about where they do today. So neither can regress; the true
   answer is between the two columns. Measuring it needs a patch set that does for cyan and
   yellow what the crosstalk set does for green.
2. **The ratio was measured at the drive the OLD matrix used.** The corrected matrix drives
   red at code 39 rather than 35, where the ratio is slightly higher, so the compensation
   overshoots by roughly 1.5 % of the added red. Second-order against a 2x gain, and it
   closes itself: the derived codes now follow the matrix, so the next crosstalk run is
   automatically taken at the new operating point.
3. **The panel used for scoring is 2026-08-23's clamp-off run**, two days old. Chromaticities
   hold across that; luminances do not.

Needs a `nixos-rebuild switch` and a **relogin**. Nothing is measured until then, and the
prediction above is what the next session should hold it to.

## 26. State at the 2026-08-25 restart (the resume point)

Written immediately before the relogin that makes §25 live. Everything below was verified,
not remembered.

### §26.1 Where the machine is

- **`nixos-rebuild switch` is DONE.** `niri.service` ExecStart points at
  **`/nix/store/7vyaa1k8bqpf4zg0r3z5blc532pxyv0w-niri-26.04`**, which carries the §25
  crosstalk-corrected matrix — checked by finding the nine corrected `GAMUT` words in that
  binary, confirming the nine superseded ones are absent, and validating the search itself
  against a known-present control (an element the correction did not touch) and a
  known-absent one.
- **The running compositor is still `bv66f7f8i1vrg2yw0km3rmvqaxvywpml`**, the §24 matrix.
  **Only the relogin is outstanding.** A switch never puts a niri patch live: the store path
  is baked into ExecStart.
- Clamp `clamp`, response `measured` (by absence of the response file), warm layer
  `gamma-hold` at R 1.0000 / G 0.7013 / B 0.4337, idle lock back on at 900 s, monitor in
  **Custom** picture mode at brightness 32, meter on the glass.
- Repo clean and pushed through `3bb479d`.

### §26.2 The first thing to do on return

Confirm the new build is actually the one running, before spending a single reading:

    grep -ao '/nix/store/[a-z0-9]*-niri[^/]*' /proc/$(pgrep -x niri)/maps | sort -u
    journalctl --user -b -u niri.service | grep 'srgb-clamp: applying'

Want `7vyaa1k8…` and `applying mode Clamp, response Measured`. If the store path is still
`bv66f7f8…`, the relogin did not take and nothing below is worth measuring.

### §26.3 The prediction to hold it to

§25's correction is falsifiable, which is the point of writing it here first:

| | live before (§24 measured) | predicted after §25 |
|---|---|---|
| green | 0.0061 | **0.0031** |
| red | 0.0005 | 0.0010 |
| blue | 0.0002 | 0.0002 |
| white | 0.0020 | **unchanged, exactly** |

White and the gray ramp are not a prediction but a guarantee: the integer row sums were
forced to the shipped values to the LSB, so if white moves at all, something other than this
change moved it.

**If green does not land near 0.0031, the crosstalk model is wrong**, and that is worth more
than the improvement. The fallback is `echo off > ~/.config/niri/srgb-clamp-mode` plus a
DP-3 modeset, which needs no rebuild.

### §26.4 The session to run

The panel will be cold after a relogin, and brightness must be at 32 to compare with
anything:

    ddcutil setvcp 0x10 32
    device-manager warmth-engine off
    cd subsystems/color-management/tools
    ./warmup-watch.py --ccss ../measurements/2026-08-25/lg-dp3/lg-27up850n-w-i1-pro-2.ccss \
        --interval 60 --log ../measurements/<today>/lg-dp3/10-warmup.txt
    ./run-lg-session.py --expect-clamp on --sets srgb,shadow \
        --ccss ... --out-dir ../measurements/<today>/lg-dp3

Score with `analyze.py` and `analyze-shadow.py`, and compare primaries **black-subtracted**
via `derive-matrix.py`'s loader — `analyze.py` prints them unsubtracted and those are not
the numbers any prediction here is on.

### §26.5 Then, and only then

Both are runtime-only and need no further rebuild, and both must wait for the new matrix
because they sit on top of it:

1. **Re-fit the warm layer.** Its multipliers were fitted against the old picture mode and
   the old matrix and have never been redone.
2. **Re-measure the brightness ladder.** White at OSD 32 is 105.5 cd/m² where §18 built the
   ladder on 100.9.

And still unmeasured from §25.4: cyan and yellow hold green at full and take the crosstalk
boost in full, with their own crosstalk never characterised.

## 27. The crosstalk correction, measured (2026-08-25, after the relogin)

§26's relogin took: running niri **`7vyaa1k8bqpf4zg0r3z5blc532pxyv0w`**, corrected `GAMUT`
words found in the running binary, `applying mode Clamp, response Measured` in the journal.
Conditions in `measurements/2026-08-25/lg-dp3/NOTES.md`, files `60-`, `70-`, `71-`.

### §27.1 The prediction held, and two parts of it were wrong in the useful direction

Black-subtracted:

| | §24 matrix | §25 matrix | predicted |
|---|---|---|---|
| R | 0.0005 | **0.0004** | 0.0010 |
| G | 0.0061 | **0.0026** | 0.0031 |
| B | 0.0002 | **0.0002** | 0.0002 |
| W | 0.0020 | **0.0022** | unchanged |

- **Green 0.0061 → 0.0026**, slightly better than the 0.0031 predicted.
- **White moved 0.0002**, the meter's own resolution. This was a guarantee rather than a
  prediction — the integer row sums were forced to the shipped values, so the correction
  moves light between a row's diagonal and its green entry without changing the row's
  total. It held, and the shadow ramp and contrast not moving say the same thing a second
  way: a gray ramp only ever sees the total.
- **Red did not pay.** §25 predicted 0.0005 → 0.0010; it measured 0.0004. The cost model
  was pessimistic about the diagonal.

Since 2026-08-23, green has gone **0.0163 → 0.0061 → 0.0026**, a factor of 6.3 across the
two changes.

### §27.2 Yellow resolved the way §25.4 hoped and could not promise

§25.4 flagged cyan and yellow as the weak point: both hold green at full and take the
green-column boost in full, and neither had had its crosstalk measured, so they were scored
optimistically with the pessimistic case reasoned to be "no worse than today".

**Yellow 0.0032 → 0.0015.** The optimistic case. Cyan is unchanged at 0.0024, which is
inside the noise at that size either way. So the boost is not being eaten at yellow, and the
open question in §25.4 is closed for the one of the two where it was large enough to see.

| | §24 matrix | §25 matrix |
|---|---|---|
| red / green / blue | 0.0020 / 0.0048 / 0.0008 | 0.0022 / **0.0014** / 0.0008 |
| cyan / magenta / yellow | 0.0024 / 0.0034 / 0.0032 | 0.0024 / 0.0033 / **0.0015** |
| ColorChecker mean ΔE00 | 1.01 | **0.98** |
| ColorChecker max ΔE00 | 1.42 (CC14 green) | **1.33** (CC10 purple) |
| over ΔE 2.0 | 0 of 24 | 0 of 24 |

**The ColorChecker maximum moved off green.** The worst patch in the set was CC14 green and
is now CC10 purple. Green is no longer the largest error anywhere in the 43-patch run, which
is the thing the user's original complaint was about.

### §27.3 Where this leaves the saga

The gamut correction is finished to the limits of this architecture. Every primary and
secondary is at or under d_xy 0.0033, the ColorChecker mean is 0.98 against the MacBook
reference's 0.73, and the worst patch in the set is 1.33 ΔE00.

**What remains is not gamut**, and none of it needs another rebuild:

1. **The warm layer has never been re-fitted.** It is back on at R 1.0000 / G 0.7013 /
   B 0.4337, multipliers fitted against the old picture mode and two matrices ago. This is
   the one item that touches what the screen looks like day to day.
2. **The brightness ladder still predates Custom mode** — white at OSD 32 is 105.6 cd/m²
   where §18 built the ladder on 100.9.
3. **Cyan's crosstalk is still unmeasured**, and at 0.0024 the measurement would be chasing
   noise. Left alone deliberately.

## 28. The three items that were not gamut (2026-08-26)

Section 27.3 closed the gamut work and left three things. All three are done, and one of
them turned out to be the answer to a question section 27 had filed as noise.

### §28.1 The warm layer had drifted a long way, and is re-fitted

Its multipliers were fitted 2026-08-21 and had survived a picture-mode change and two matrix
re-derivations untouched. Measured, the lived white sat **d_xy 0.0096** from the MacBook
reading it exists to match — the reference it hit to 0.0004 when it was new.

Re-fitted on glass with a measured Jacobian, converging in one Newton step:
**G 0.7013 → 0.6826, B 0.4337 → 0.4065**, lived white **0.4463,0.4087 → 0.4552,0.4106**,
d_xy **0.0096 → 0.0006**, confirmed at three brightnesses. In `warm-layer.nix`, so it
survives a rebuild.

**The bug this uncovered is worth more than the fit.** `device-manager warmth-engine off`
discards runtime multipliers and re-acquiring reloads the module's reference values rather
than restoring what was there. Releasing the layer for one clean reading therefore reverted
the fit, and the next measurement reported the freshly-fitted white as the old one — no
error, just the previous answer. This is the accepted-but-ignored shape: the write succeeded
and the state was replaced by something else later. Caught only because the number was
recognisably the *old* number. Both `measure-ladder.py` and `run-lg-session.py` now capture
the multipliers before releasing and restore them explicitly.

### §28.2 The ladder moved uniformly, and both presets came down

Every step reads **+4.7 to +4.9 %** brighter than section 18, which is the picture-mode
change and nothing else — the ratio is the same at 18, 20, 21 and 32.

Warm-layer transmission at the new multipliers is **0.5371–0.5372** across OSD 16, 17, 19
and 21: four brightnesses agreeing to one part in five thousand, which is the strongest
evidence yet that brightness does not drag chromaticity on this panel.

Both presets were aimed above their targets. `warm-matched` **21 → 19** (41.4 lived against
a 41.8 target, −1.0 %); `clean-matched` **18 → 16** (68.6 clean against 69.8, −1.7 %). OSD 17
was measured rather than interpolated to settle the clean pick — it reads 71.74, +2.8 %, so
16 wins. Both are in `device-manager.nix`, whose own description had gone stale: it claimed
the meter had left and the values were not re-derivable, which stopped being true when the
meter came back.

### §28.3 The secondary residual is two bright channels, not the dim one

Section 27 recorded that cyan sat at 0.0024 and called measuring it "chasing noise". That
was wrong, and the thing that showed it was looking at **magenta**: black-subtracted, every
secondary sits 0.002–0.003 further from spec than a model built from the primaries predicts,
and magenta holds nothing at the drive level the green-column boost touches. Whatever the
cause is, it is common to all three and it is not dim-channel starvation.

Measured, driving cyan and yellow at the codes the clamp actually emits:

| | summed alone | measured together | d_xy | luminance ratio |
|---|---|---|---|---|
| yellow, R240 + G255 | 0.4333, 0.5248 | 0.4312, 0.5267 | **0.0029** | **0.9900** |
| cyan, G254 + B245 | 0.2199, 0.3199 | 0.2209, 0.3232 | **0.0035** | **0.9898** |

**Two channels near full are not additive on this panel: about 1 % of the luminance goes
missing and chromaticity shifts 0.003.** That is the size and the shape of the residual.
Section 22 measured additivity only at full white (R+G+B, d_xy 0.0009) and that turns out to
be the one case where it holds — a three-channel sum can be additive while a two-channel one
is not.

**This one no correction reaches.** It is not a matrix error and not a drive-level error: the
panel emits less than the sum of what it emits separately, which is a nonlinearity in the
panel, and the clamp has no term for it. It bounds the secondaries at their current
0.002–0.003 and there is nothing in this architecture to spend on it.

Two cautions recorded with the data. The **dim-channel** ratios from the same run are
differentials of ~0.5 cd/m² on ~140 cd/m² totals and sit at the meter's floor — cyan's reads
1.4832, more light beside its neighbours than alone, which is not a shape starvation can
take, so it is noise rather than a finding. And the **control reproduces for yellow (0.0018
against the clamp-on 0.0021) and not for cyan (0.0049 against 0.0024)**, because yellow's
dominant channel is exactly code 255 while cyan's two bright channels are 254.35 and 244.55
rounded to integers; the clamp's own path is not 8-bit quantised, so this method reproduces
it only where the bright codes land on integers.

### §28.4 Where the project stands

Gamut is finished (§27). The warm layer is re-fitted and the ladder re-derived, both with
the meter still on the glass. The one error left with any size in it — the secondaries'
0.002–0.003 — now has a measured cause, and that cause is outside what a CTM and two 1-D
LUTs can express.

Nothing outstanding needs the meter. The warm-layer multipliers and the two brightness
presets need a `nixos-rebuild switch` to become the defaults; both are already live at
runtime, so the screen is correct now either way.

## 29. Re-characterised, and the real gap named (2026-08-26)

Run overnight after the switch, prompted by the user reporting that the colours still did not
look like the Mac's. Everything in the subsystem re-measured in one sitting:
`measurements/2026-08-26/lg-dp3/`.

### §29.1 The calibration is finished, and finished is not the same as matching

**For sRGB content this display is now essentially exact.** Black-subtracted, clamp on:
red **0.0003**, green **0.0018**, blue **0.0002** from spec, rendered gamut **1.003× sRGB**.
The MacBook's own screen renders sRGB at 1.03×. On sRGB content the LG is now *more* accurate
than the reference it has been chased against for six weeks.

The 43-patch mean came out 1.05 against last night's 0.98, and that is the panel: clean white
drifted 0.3111,0.3274 → 0.3103,0.3261 over the seven hours between the runs, d_xy 0.0019,
which costs about 0.07 ΔE00. **The correction is now tighter than the monitor holds
overnight.** That is the floor for anything static, and it means further matrix work has
nothing left to buy.

### §29.2 What the eye is actually reacting to

The sRGB set cannot see it. The P3 set can:

| | gamut area |
|---|---|
| this machine, P3-tagged content | **1.004× sRGB** — identical to its sRGB rendering |
| this panel's native maximum (clamp off) | 1.106× |
| the MacBook's own screen, same P3 page | **1.35×** |

**Wide-gamut content gets nothing extra here.** The browser converts P3 to sRGB before
scanout because there is no protocol to tell it otherwise, and the clamp then squashes what
is left. Photographs, video and a large share of modern web content are P3-tagged.

The gap splits, and only half is ours:

- **1.004 → 1.106 is software.** Recovering the panel's own excess for wide-gamut content
  needs per-surface colour management. **niri 26.04 has none** — the running binary carries
  `zwlr_gamma_control` and not one colour-management protocol (checked for
  `wp_color_manager_v1`, `wp_color_management_surface`, `xx_color_manager`,
  `frog_color_management`). This is §13's finding, now with a number on it.
- **1.106 → 1.35 is the panel.** The LG is a 1.11× sRGB display; §14.6 established that its
  EDID overstates its excess by 3.3×. Custom mode did not change it (1.107× measured). No
  software reaches this. **Saturated colour on the MacBook's own screen is beyond what this
  monitor can produce**, and no amount of work here will change that.

### §29.3 The comparison this project has never made

The user's acceptance test is not "the LG against the MacBook's screen" — it is *"when we
plug the Mac into the LG we see those colours perfectly on the LG."* Those are different
tests, and the second is far better: it puts both pipelines on **one panel**, so the 1.11×
ceiling cancels and whatever remains is this machine's software.

It has never been run. It is written up in `2026-08-26_mac-into-the-lg.md` and needs a cable
and fifteen minutes. Note what it implies: if Mac→LG looks right and NixOS→LG does not, on
the same panel and the same picture mode, the difference cannot be gamut — both are bounded
at 1.106×. It would have to be tone, the warm layer, brightness, or the monitor keeping a
different picture mode per input, which is worth checking before anything else.

### §29.4 The correction to the record

**The MacBook has not been sold.** It answers on the LAN in 0.4 ms
(`174-macbook-pro-2024`, active). Since §15 this document has said it was leaving, and the
urgency of that shaped the whole capture strategy; two tools and a device-manager option
description had since hardened it into "not re-derivable" and "the only reference left".
Both were wrong, and the second one was used as a reason not to re-measure. Corrected in the
tools; the historical sections stand as what was believed at the time.

### §29.5 What is left, in order of what it would actually change

1. **Run the Mac→LG comparison.** Cheap, decisive, and the only test that isolates software
   from panel.
2. **Decide the clamp trade deliberately.** On: sRGB exact, wide-gamut flat. Off: everything
   at 1.106×, so sRGB runs ~10 % oversaturated but wide-gamut content stops being squashed.
   The mode is a runtime file plus a modeset — no rebuild — so this can be a toggle rather
   than a decision. That is the honest shape of §13's trade-off, and it has never been
   offered as a choice.
3. **Per-surface colour management, when niri has it.** That converts item 2 from a trade
   into having both. Nothing to do but watch for it.
4. Nothing else needs the meter.

## 30. The lived state solved against the Mac exactly (2026-08-26)

The user asked for the Mac's brightness *and* the Mac's warmth, permanently. Both are now
solved for together rather than one at a time, and written into the config.

### §30.1 Why one dial could not do it

The panel's brightness control is integer 0–100 and one step is about 2.4 %, so the Mac's
41.80 cd/m² falls between two notches: OSD 20 measured 41.21, OSD 21 measured 42.84. Neither
is reachable, and the earlier presets were chosen as "whichever notch is closest".

The warm layer's three multipliers are the finer dial. Scaling all three together moves
luminance while holding the channel ratio — that is `tools/trim-luminance.py`, which landed
41.804 in one step from OSD 21. But that only fixes luminance; the white was still
0.4572,0.4109 against the Mac's 0.4557,0.4108.

**Three targets, three dials, exactly determined.** `fit-warm-layer.py --luminance` now
solves x, y and cd/m² at once on a measured 3×3 Jacobian, with the same divergence guard as
the 2-D path. It converged in one iteration:

| | R | G | B | white | cd/m² |
|---|---|---|---|---|---|
| before | 1.0000 | 0.6826 | 0.4065 | 0.4570, 0.4112 | 41.21 (OSD 20) |
| **solved** | **0.9854** | **0.6762** | **0.4046** | **0.4554, 0.4109** | **41.77** (OSD 21) |
| the Mac | | | | 0.4557, 0.4108 | 41.80 |

Confirmed by an independent read after applying: **41.773 cd/m², 0.4554,0.4109** — −0.06 % on
luminance and d_xy 0.0003 on colour.

**Red comes off unity to do this**, which the module had described as an invariant ("red is
the anchor and stays at unity"). It is not an invariant, it was a consequence of only ever
solving chromaticity: hitting an exact luminance *between* notches means trimming down from
the notch above, and that headroom has to come from somewhere.

### §30.2 What is now permanent, and what still is not

In the config and evaluated from the flake: `warmLayer.red/green/blue` = 0.9854 / 0.6762 /
0.4046, and the `warm-matched` preset moves **19 → 21** (80.2 cd/m² base, 41.8 on glass).
Needs a `nixos-rebuild switch`; no relogin, since gamma-hold is a user service.

**The exactness is not permanent and cannot be.** Clean white was measured three times in the
twelve hours around this: 0.3111,0.3274 at 22:17, 0.3103,0.3261 at 06:00, and 0.3112,0.3276
at 07:00 — it moved out and came back. Luminance at a fixed OSD drifted 2.4 % overnight,
which is forty times the 0.06 % gap just closed. **What is permanent is the aim, not the
landing.** The value of doing it exactly was never the last 1 % of brightness; it was
confirming the two dials are separable — 2 % of brightness moved warmth by 1 K — and that
the three-target solve converges in a single step, so re-aiming is a two-minute job whenever
it is wanted.

## 31. Two things the instrument was hiding (2026-08-26)

Measured while answering "why would our white point drift". Both change how earlier numbers
in this document should be read. The readable summary of where the whole effort stands is
`2026-08-26_matching-the-mac.md`; this section is the evidence.

### §31.1 Every black level here is room light

With the screen showing black the meter reads **0.0878 cd/m²**. With the output disabled and
the connector's `dpms` confirmed `Off` — first attempt got this wrong by reading after three
seconds, before the monitor had blanked — it reads **0.0878 cd/m²**. Identical.

**The panel's true black is below the room light reflecting off the glass into the meter**, so
every "black" in this document is the room. The consequences:

- **Every contrast ratio quoted here is white ÷ room light.** 699:1, 903:1, 917:1, 930:1,
  973:1 — none of them are panel specifications, and they move with the lamps and the hour.
  §16.3's "contrast 733:1 vs the Mac's unmeasurable black is the one gap that is NOT fixable"
  is still true in conclusion but wrong in evidence: the number was never the panel's.
- **The black subtraction is unaffected and stays.** Subtracting a flare term before judging
  chromaticity is exactly right whether the flare is the panel's or the room's, so every
  black-subtracted result in this document stands.
- The Mac's 0.0000 cd/m² black (§14.6) was measured on a different day in a different room
  position; it is not evidence that the Mac leaks less, only that it was read below the floor
  that day.

### §31.2 The white drift is real, sub-visible, and not the room

Clean white at a fixed OSD, three readings in twelve hours: 0.3111,0.3274 → 0.3103,0.3261 →
0.3112,0.3276. Out and back.

**Ambient is ruled out by measurement.** Adding the measured room term to a white reading moves
it 0.00009 — **21× smaller** than the 0.0019 observed. What remains is backlight LED
temperature (blue emitter behind a yellow phosphor, shifting at different rates as the junction
warms), room temperature, and the meter's own thermal drift, which cannot be separated without
a second instrument.

**In perceptual units the drift is Δu'v' 0.0012, below the 0.002–0.004 threshold for noticing.**
§29.1 called it "the same size as the entire remaining white-point error" and let that imply it
mattered; the correction is that it is measurable and invisible. Its significance is as a
floor: **the calibration is tighter than the panel holds overnight**, so static correction has
nothing left to buy.

### §31.3 The lived state, confirmed after the switch

| | this machine | the Mac | difference |
|---|---|---|---|
| brightness | 41.80 cd/m² | 41.80 | −0.01 % |
| white | 0.4557, 0.4109 | 0.4557, 0.4108 | Δu'v' **0.00006** |
| warmth | 2761 K | 2760 K | +0.8 K |

51× inside a just-noticeable step. `warmLayer` reference reads 0.9854 / 0.6762 / 0.4046 with
`atReference: true`, OSD 21, so this is what the machine boots into.

## 32. Which layer owns what: the clamp is not a free toggle (2026-08-26)

§29.5 and §31 both proposed offering the clamp as a user-facing toggle, on the grounds that
the mode is a runtime file plus a modeset. The mode is. The *result* is not, and this measures
why. Readable version in `2026-08-26_matching-the-mac.md`.

White measured in all four combinations at OSD 21, nothing else touched:

| | brightness | white | warmth |
|---|---|---|---|
| **A — clamp ON, warm ON** (lived) | 41.85 | 0.4555, 0.4109 | **2764 K** |
| **B — clamp ON, warm OFF** | 80.28 | 0.3111, 0.3272 | 6607 K |
| **C — clamp OFF, warm OFF** (raw panel) | 83.37 | 0.3169, 0.3193 | 6338 K |
| **D — clamp OFF, warm ON** | 44.37 | 0.4654, 0.4014 | **2542 K** |

### §32.1 Three mechanisms, cleanly separated

- **Brightness is resident in the monitor** over DDC `0x10` and no compositor stage touches
  it. The clamp does cost light as a by-product: its row sums (0.8811 / 1.0 / 0.9248) scale
  the channels down, so **clamp off is 3.7 % brighter** (B vs C) at the same OSD value. Worth
  remembering when comparing any luminance across a mode change.
- **Warmth is the warm layer**, a `zwlr_gamma_control` ramp, and it survives a clamp toggle —
  D is still warm. The two are genuinely different mechanisms.
- **Gamut accuracy is the clamp.** C vs B is the clamp's whole job on white: 269 K and
  Δu'v' 0.0079.

### §32.2 But they compose in series, and the warm fit is clamp-specific

The multipliers act on the signal *after* the CTM has reshaped it — `set_gamma` composes them
into the same GAMMA_LUT that carries the re-encode (`lut[i] = ramp[OETF(i)]`). They were
fitted in §30 with the clamp on. With it off they are applying to a different signal:

**A vs D, identical multipliers, clamp toggled: white moves Δu'v' 0.0110 and warmth
2764 K → 2542 K.** That is about 4× the noticing threshold, and it does not present as
degraded colour — it presents as the screen going visibly more orange and brighter.

**So the clamp toggle as proposed would have been a regression, not a choice.** A real toggle
needs a *second* set of warm multipliers fitted for the clamp-off state and switched together
with the mode — roughly ten minutes with `fit-warm-layer.py --luminance`. Until that exists,
the mode file is a diagnostic lever, not a user-facing switch. §29.5 item 2 and §31 are
corrected accordingly.

### §32.3 The clamp-off white is also not what §14.6 measured

C reads 0.3169, 0.3193 — 6338 K. §14.6's native panel was 7237 K before any correction, and
the Custom-mode clamp-off runs put it near 0.3167, 0.3188. C agrees with the latter, so the
panel's native white has not moved; the 7237 K figure belongs to the pre-Custom, pre-ccss era
and should not be quoted as current.

## 33. Recalibrated for Custom Game (2026-08-26 evening)

The monitor's picture mode moved from **Custom (`0x0b`) to Custom Game (`0x0e`)** and the whole
calibration was re-derived. Conditions and full numbers in
`measurements/2026-08-26/lg-dp3-customgame/NOTES.md`.

### §33.1 The mode was the wrong target all along

**The Mac's input on this monitor has been in Custom Game the entire time.** So "plug the Mac
into the LG and it looks perfect" — the acceptance test this whole effort exists to satisfy —
was always a statement about a panel state this machine was not using. §23 moved the monitor
to Custom because the panel accepted the correction better there (crosstalk 0.49 → 0.84), which
optimised for the arithmetic rather than for the thing being matched. That was the same class
of error as §14's: choosing the target that measures well over the one being compared against.

The user also identified part of why it looks better, and it is not colour: **Custom Game runs
sharpness 100 where Custom runs 50.** Two things follow. **VCP `0x87` reads 50 in both modes** —
it does not track the per-mode value, exactly as `0x15` is undeclared yet readable, so DDC
cannot see this and the OSD was the only route. And **a colorimeter reading a flat field cannot
detect edge enhancement at all**, so no measurement in this document would ever have found it.
Worth keeping: when a perceptual report and the instrument disagree, check whether the
instrument is even sensitive to the thing being reported.

### §33.2 What the mode changes, and what it costs

The primaries are **identical** between the modes — same colour filters, gamut 1.107× vs
1.106×. Custom Game changes the white (0.3059,0.3085 against 0.3162,0.3186), runs **11 %
dimmer**, and lifts black 19 %.

**It is also about half as correctable:**

| beside full green | Custom Game | Custom |
|---|---|---|
| red arriving | **0.359** | 0.763 |
| blue arriving | **0.600** | 0.923 |
| yellow 2-channel additivity | 0.974 (d_xy 0.0072) | 0.990 (0.0029) |
| cyan 2-channel additivity | 0.988 (d_xy 0.0092) | 0.990 (0.0034) |

Only 36 % of the red the matrix asks for arrives. This is §23's original finding, now the
accepted price of the mode rather than a reason to leave it.

### §33.3 What was built

Response curve re-derived from this panel's ramp (power fit 2.1034, monotone, round trip
2e-16, **one session only** — a second ramp would halve the knot noise). Matrix and fold
re-solved: rows **0.913188 / 1.0 / 0.828124**, blue moving 0.9248 → 0.8281 because the native
white is much cooler here. Crosstalk folded in by §25's diagonal method: green column
0.013187 → 0.036734 on red, 0.037858 → 0.063116 on blue, every row sum held to the LSB.

**Predicted: green 0.0183 → 0.0057, mean of all seven 0.0035 → 0.0025.** Cyan and yellow are
predicted *worse* (0.0003 → 0.0027, 0.0037 → 0.0073) because the boost is 2.8× here against
Custom's 1.3×; both are scored without a crosstalk term and this mode has strong crosstalk
there, so some of it will be eaten. The measurement decides.

**Custom's best was green 0.0026. Custom Game's predicted best is 0.0057.** That is the
deliberate trade, made with the numbers in hand.

Built and verified in `6k777ly387aizn7yqqi7qfiz93ams18x`. **Needs a switch and a relogin.**
Then: verify, re-fit the warm layer (its multipliers are Custom-mode), re-derive the ladder and
both presets (11 % dimmer moves every cd/m² figure).

## 34. Sharpness was the whole of it; Custom Game abandoned (2026-08-26 late)

§33 recalibrated for Custom Game. That calibration is **abandoned in place** — its constants
remain at commit `e46b4dd` — because the thing it was chasing turned out to be a single
monitor control that Custom can have for almost nothing. Evidence in
`measurements/2026-08-26/lg-dp3-sharp100/NOTES.md`.

### §34.1 The user's report was never about colour

"Text is easier to read in Custom Game." Custom Game runs **sharpness 100**, Custom runs 50.
Two things had to be ruled out before acting on that, and both were reasoning rather than
measurement — this document had twice asserted that sharpness cannot affect a flat-field
reading without testing it.

**Sharpness does not cost colour accuracy.** Same build, same mode, same brightness, only the
sharpness changed: ColorChecker mean **1.05 → 1.00**, max 1.48 → 1.39, white 0.0020 → 0.0013
from D65. Individual primaries move both ways by less than the panel's own overnight drift.

**And sharpness is not what collapsed Custom Game's crosstalk.** Red arriving beside full
green: Custom at sharpness 50 **0.7627**, Custom at sharpness 100 **0.7139**, Custom Game
**0.3590**. Sharpness costs 0.05; the mode costs 0.40. **The collapse belongs to the mode's
internal processing.**

So Custom with sharpness 100 wins on every measured axis and ties on the one that prompted the
switch. Reverted to the Custom constants, which are proven and needed no re-derivation; the
running build was already `7vyaa1k8…`, so **no rebuild and no relogin were required.**

**What is actually set: 80, not 100.** The OSD only moves sharpness in tens, and the user
settled on 80 after judging 100 over-sharp — a taste call on edge halos, which is the right
basis, since the accuracy difference across the entire 50→100 range is 0.05 of ColorChecker
mean and 0 of 24 patches over threshold at either end. **No run was taken at 80** and none is
warranted: the quantity 80 would move is smaller than the drift between two nights. Every
"this machine" figure in this document therefore comes from the sharpness-100 run, and the
lived screen is a hair softer than that.

### §34.2 Two more controls that read one thing and do another

From the user's OSD, neither visible from here:

- **Black Stabilizer is 60 in Custom Game against 50 in Custom.** That explains §33's black
  floor — 0.1379 versus 0.1157 — as a deliberate shadow lift, not a measurement artefact.
- **The colour settings are locked out entirely in Custom Game.** So the mode ignores the
  colour preset and RGB gains, while DDC reports 6500 K and 50/50/50 for *both* modes. This
  accounts for the white shift with no further theory.

**Corrected 2026-08-26 late.** This section first read "three controls whose DDC value is not
what the panel is doing … a VCP read is evidence about the bus, not the glass". Too broad.
`0x87` reads **80** once the user set 80 **in Custom** — it tracks fine there. What it reported
while *Custom Game* was active and using 100 was 50, i.e. not the value in effect.

The accurate finding is narrower and more useful: **Custom Game LOCKS several controls — the
colour settings are greyed out in its menu entirely — and DDC then reports values that are not
what the panel is using.** In Custom the reads are trustworthy. So the rule is not "distrust
DDC on this panel", it is **"a mode that locks a control also lies about it"**, and the OSD is
the only ground truth while such a mode is active. `0x15` and `0x87` remain undeclared in the
capability list yet readable, which is a separate quirk and unrelated to accuracy.

### §34.3 The generalisable mistake

§33.1 recorded that §23 optimised for the arithmetic instead of the thing being matched. §34
is the sharper version: **the instrument could not see the quantity the user was reporting.**
A colorimeter integrates a flat field; edge enhancement is spatial; the two do not intersect.
Every number in §33 was real and none of them bore on the complaint.

**When a perceptual report and the measurements disagree, the first question is not "which is
right" but "is the instrument sensitive to what is being described".** Had that been asked on
first hearing, the Custom Game recalibration would not have happened.

### §34.4 Left undone deliberately

The shipped crosstalk correction was derived against ratio 0.7881; at sharpness 100 it is
0.7139. Green measured 0.0016 here against 0.0006 at sharpness 50, consistent with that.
Re-deriving would recover perhaps 0.0008 on green and costs a rebuild and a relogin — below
the drift floor, so not done.

## 35. The Mac drives this monitor worse than we do (2026-08-26)

The one-panel comparison, finally run. Conditions and full numbers in
`measurements/2026-08-26/lg-dp3-from-mac/NOTES.md`. **It overturns the premise of the whole
effort.**

### §35.1 The measurement

One panel, one picture mode, two computers, minutes apart. The LG in **Custom** on both
inputs — switched deliberately, because the Mac's input had been in Custom Game throughout
and a mode difference would have measured the mode. Night Shift off, no other adjustment,
profile "LG HDR 4K", nothing else applied. **Two runs agreeing to 0.13 % per channel.**

| | Mac → LG | this machine → LG |
|---|---|---|
| ColorChecker mean ΔE00 | **2.76** | **1.00** |
| max | 5.57 | 1.39 |
| over ΔE 2.0 | **15 of 24** | **0 of 24** |
| white | 5081 K, **0.0191** off D65 | 6609 K, **0.0013** off D65 |
| green / yellow d_xy | 0.0303 / 0.0344 | 0.0016 / 0.0018 |

### §35.2 Why, and it is a mistake this document already documented

| | gamut rendered |
|---|---|
| panel native, clamp off | 1.107× sRGB |
| **macOS** | **1.053×** |
| **this machine** | **1.000×** |
| EDID claim | ~1.35× |

macOS corrects **halfway**. That is a correction aimed at a panel that is not this one, and
§14.6 established why a profile would be wrong here: **the EDID overstates this panel's gamut
by 3.3×.** macOS builds its profile from what the display *reports*; this machine's matrix
was derived from what the display *measures*. That is the entire difference, and it is the
same trap §8 fell into when the first clamp was built from EDID numbers and read flat.

The white is a second, independent error, and not merely a cast: adapting the Mac's primaries
onto our white still leaves blue out by 0.026 and green by 0.025.

**Inference, not proof:** the profile mismatch fits every number but the ICC profile itself
was not read. Doing so is the step that would settle it.

### §35.3 What this does to the project's premise

Since §14 this work has treated the MacBook as the reference and this machine as the thing
chasing it. **On the MacBook's own screen that was correct** — it measures ColorChecker 0.73,
and §14.6's conclusion that "the Mac values ARE the sRGB spec" holds for that panel.

**On this monitor it is false.** The Mac's advantage was its panel — a 1.35× mini-LED against
this 1.11× IPS — not its colour management. Given the same hardware, this machine is three
times more accurate.

It also explains the report that opened this session: that the LG "looks perfect" driven by
the Mac. It does not measure perfect. What was being responded to was **sharpness** — the
Mac's input sat in Custom Game at sharpness 100 while this machine's was in Custom at 50
(§34). Warm and sharp reads as pleasant; it is not accurate. Both halves of that impression
have now been measured and neither was colour management.

### §35.4 What is actually left

The gamut and white work is finished and better than the reference it was chasing. What
remains is unchanged by this and still true:

1. **Wide-gamut content** — we render P3 at 1.004×, the MacBook's own screen at 1.35×, and
   half that gap is this panel's 1.11× ceiling (§29.2). Nothing here touches it.
2. **Text rendering** — a typography question, not a colour one, and the lever is stem
   darkening rather than monitor sharpness (§34, and the section in
   `2026-08-26_matching-the-mac.md`). **Closed 2026-08-27:** stem darkening is on with an
   explicit curve and has been judged. The toggle alone measured as no change at all; the
   curve is worth +11.3% ink. It reaches Ghostty and nothing else — Chromium, Qt Quick and GTK
   were each measured and none honours it — so it was never going to answer a desktop-wide
   text complaint. Sharpness is no longer blocked on it and can be retuned at will.
3. **Reading the ICC profile** macOS is using, to convert §35.2 from inference to fact.

## 36. OPEN LEAD: the warm layer scales in the wrong space (2026-08-26)

**Not a conclusion. The strongest unexplained thing on the table, with numbers, recorded
before the session stops.** Two explanations were advanced today and both were wrong; this
one is written down so it can be tested rather than believed.

### §36.1 The report

Colours look wrong against the MacBook in ordinary use — a dark green terminal background
reading teal, a tan Obsidian panel reading off — *while the white points match to 0.0004*
(§30: ours 0.4556, 0.4112 against the Mac's lived 0.4557, 0.4108).

That combination rules out the white point, and it rules out the panel: §35 measured this
same LG driven by the Mac and it renders **worse** than we do on gamut and white (2.76
against 1.00) with the warm layer off.

### §36.2 The mechanism

`gamma-hold.c` builds its ramp as

    table[c][i] = (i / (n-1)) * m[c]

which is a multiply in **encoded** space. A white-point shift is a scale of **linear light**
(von Kries). The two agree exactly at one point — the top of the ramp, i.e. white — and
diverge everywhere below it, worst where the encoding curve is steepest, which is the darks.

**Corrected the same evening, before anything was built on it.** The first numbers written
here — 2.91× excess blue in a dark green — were computed with the **sRGB** curve. The ramp
does not sit on the sRGB curve; it sits on the **panel's measured curve**, which is far closer
to a pure power law, and a pure power law makes an encoded multiply an exact linear scale.
Redone against the panel's own knots, blue light surviving the ×0.4046 multiply:

| code | surviving now | should be | ratio |
|---|---|---|---|
| 255 (white) | 0.134 | 0.134 | 1.00× |
| 128 | 0.128 | 0.134 | 0.96× |
| 64 | 0.155 | 0.134 | 1.16× |
| 32 and below | 0.161 | 0.134 | **1.21×** |

**The mechanism is real and the magnitude is small.** Excess blue in the darks, but 1.21×,
not 2.9×, and slightly *deficient* around mid grey rather than uniformly excessive. On the
dark green in question the correction moves the colour by **Δu'v' 0.0036** — at the
just-noticeable threshold (0.002–0.004), against the 0.019 that separated us from the Mac in
§35.

**So this does not explain the report.** It is a genuine defect worth fixing and it is not
what turns a velvety green into a teal. The reported problem remains unexplained.

**It also explains why every measurement missed it.** Every ColorChecker run was taken with
the warm layer OFF. The layer has only ever been verified at its white point, which is the
one place the error vanishes.

§18.7 records how the multipliers were arrived at, and it is the same story from the other
side: light-domain scales were solved first, the glass then read 0.014 off "(the encoded→light
exponent through DEGAMMA→CTM→GAMMA is not a clean 2.2)", and a meter loop closed the gap in
three steps. That loop was closed **on white**. The discrepancy it was correcting is this
one, and forcing white to land hid it everywhere else.

### §36.3 What would settle it, and what would fix it

- **Test:** measure a ColorChecker set with the warm layer ON. Still never run, and still the
  only thing that would characterise the warm state rather than reason about it. Expect a
  small effect: the predicted error is at the visibility threshold.
- **The fix is written and builds** (`gamma-linear.c`, a variant of `gamma-hold.c` carrying the
  same RESPONSE_KNOTS the clamp uses: decode → scale linear light → re-encode). White is
  bit-identical by construction — `panel_encode(panel_decode(1.0) * panel_decode(m))` is `m` —
  so §30's Mac parity survives untouched. Not deployed: it fixes 0.0036 of a problem that
  looks much larger than that.
- **Partly answered, 2026-08-26.** The operator corrected a standing error in this record:
  the Mac's lived warmth is **True Tone + the built-in Night Shift**. It was written down as
  "f.lux" throughout and f.lux is not installed. Every measurement stands; only the
  attribution was wrong, and it was reattributed across this document,
  `2026-08-21_lived-white-match.md` and `measurements/2026-08-20/macbook/NOTES.md`.

  **This makes the lead stronger, not weaker.** f.lux would have been the same family as
  ours — it drives the video card's gamma LUT, and its own bug tracker carries a
  "changes gamma curve (lifts shadows)" thread. **Night Shift is not.** Apple computes the
  shift in CIE xyY and applies it through Core Image compositing in WindowServer, and True
  Tone lives in the display pipeline. So **both** of the Mac's warm layers are colorimetric,
  and nothing on that machine reaches this white by multiplying a gamma ramp. We reach the
  same white with nothing but that multiply.

  Still unverified: Apple's exact transform, from descriptions rather than source. A correct
  comparison needs the Mac metered in its lived state *per patch*, not just at white.
- **Fix, if confirmed:** decode, scale in linear light, re-encode inside `set_ramps`. The
  white point does not move — it is the one point already correct — so the Mac parity
  established in §30 survives the change.

### §36.4 The process failure worth keeping

Two mechanisms were asserted today before the state was read: a blue black floor, then
chromatic adaptation to a warm white. Both describe real effects. Neither was checked against
what was actually applied, and one command (`device-manager warmth`, plus the journal line
naming the output) would have shown the warm layer live on DP-3 at the start.

**The rule §34.3 already stated, in a new form: before explaining a discrepancy, read the
state of every stage that could produce it.** Not the intended state — the applied one.


## 37. §36 refuted by measurement (2026-08-26)

The ColorChecker set with the warm layer ON, the one gap in the data since §18, finally ran —
twice, minutes apart, same panel and sensor placement: once with the shipped `gamma-hold`, once
with `gamma-linear` swapped in. Full record in
`measurements/2026-08-26/lg-dp3-warm-on/NOTES.md`.

### §37.1 The raw number is a trap

The standard analysis reports **mean ΔE00 7.58, 21 of 24 over threshold** for the warm state.
Nearly all of it is artefact. The metric divides XYZ by the measured white, which is a crude
adaptation, and it breaks down at Δu'v' 0.0849 from D65. **A mathematically perfect warm
display scores 7.32 by the same metric.** The black floor contributes almost nothing
(7.58 → 7.16 when subtracted), which finally kills the first explanation offered this session.

### §37.2 The correction made it worse

Scored against a modelled ideal — the cold run's primaries scaled per channel in linear light
to the same white:

| | mean | max | over 2.0 |
|---|---|---|---|
| shipped, multiply in encoded space | **2.90** | 6.27 | 20/24 |
| `gamma-linear`, scale linear light | **3.10** | 7.28 | 16/24 |

Worse, and worse on precisely the patches the fix targeted: orange yellow 6.27 → 7.28, orange
6.26 → 7.26, yellow 5.70 → 6.36.

**§36 is refuted. `gamma-linear.c` must not ship.** It is kept in `tools/` as the record of a
tested and rejected hypothesis, not as a pending fix.

### §37.3 The model is what failed, and that matters more

If the encoded-space multiply were the defect, `gamma-linear` — built on the same assumption as
the ideal it was scored against — would have landed near zero. It landed further away than the
thing it replaced. **Two implementations that differ from each other while sitting equidistant
from a reference are evidence against the reference**, not evidence of two similar defects.

The likely gap: the ramp is composed into the clamp's re-encode as `lut[i] = ramp[OETF(i)]`, so
it does not act on the signal that model describes. **Nothing further should be built on it,
and the 2.90 must not be quoted as a display error.**

### §37.4 The lesson, on its fourth repetition today

Four mechanisms were proposed for one report — blue black floor, chromatic adaptation to a warm
white, encoded-space multiply, and the raw warm ΔE00. Each was argued from a model. Every one
died the moment it met a measurement, and the fourth died to a control that took two minutes:
*score a known-perfect display with the same metric and see what it gets.*

§34.3 asked whether the instrument can see the quantity being reported. **§37 adds the
companion: before trusting a number, run the null case through the same pipeline.** A metric
that gives 7.32 for perfection cannot be read as an error bar.

### §37.5 What the warm state still needs

A reference that assumes nothing about our pipeline: **the same panel driven by the Mac in its
lived state, True Tone ON and Night Shift ON.** Both machines warm, both as actually used, one
panel, per patch. That is the comparison behind the original report and it has never been run —
§35 measured the Mac with everything switched off, which answers a different question.

## 38. The reference was wrong the whole time (2026-08-27)

**The project compared against the MacBook rendering sRGB content. The operator looks at the
MacBook rendering WIDE-GAMUT content. Those are different by 31%, and everything follows.**

### §38.1 The observation that forced it

Three independent times, across two compositors, the operator preferred the panel with **no
correction at all** and called every corrected state wrong:

| state | gamut | reported |
|---|---|---|
| niri + our clamp | 1.000× | "very teal" |
| KDE, no profile | **1.107×** | **"way closer to my MacBook"** |
| KDE + a Mac-matched ICC | 0.985× | "way off … looks like it did with niri" |

Three trials, monotonic in saturation, with the compositor varying and the preference not.
That is not noise, and by §37.4's rule the thing to question is the reference, not the eyes.

### §38.2 The measurement that was sitting in the record since August

`measurements/2026-08-16/macbook/` holds two runs of the same panel:

| MacBook rendering | R | G | B | gamut |
|---|---|---|---|---|
| **sRGB content** (`00-srgb-patches`) | 0.6489,0.3383 | 0.3005,0.6056 | 0.1489,0.0615 | **1.027×** |
| **P3 content** (`01-p3-patches`) | 0.6752,0.3248 | 0.2638,0.6922 | 0.1488,0.0616 | **1.346×** |

Every "match the Mac" target in this document was drawn from the first row. **The operator's
terminal and Obsidian are not sRGB-rendered surfaces on macOS** — Ghostty exposes
`window-colorspace = display-p3`, and Electron renders in the display's space. What they look
at every day is the second row.

### §38.3 Why every correction made it worse

Their reference is ~1.35×. This panel's ceiling is 1.107×. So on the only axis that matters to
the comparison, **the uncorrected panel is the closest this hardware can get**, and every step
toward sRGB accuracy is a step away from the reference:

    1.346x   what they actually see on the Mac
    1.107x   LG uncorrected          <- the best available, and what they picked, three times
    1.027x   MacBook rendering sRGB  <- what this project chased for two months
    1.000x   LG + our clamp          <- the furthest, and the thing we built

**The clamp is not broken. It works exactly as designed, and the design was aimed at the wrong
target.** §35 found we drive this panel three times more accurately than macOS does; that
remains true and remains beside the point.

### §38.4 The rule, earned for the third time

§34.3: ask whether the instrument can see the quantity being reported. §37.4: run the null case
before trusting a number. **§38: verify the REFERENCE is the thing being compared to.** Two
months of measurement were correct, repeatable, and pointed at a MacBook state the operator
never looks at. Nothing in the numbers could have caught it, because the numbers were never
wrong.

### §38.5 What this settles

- **Do not clamp this panel for daily use.** Uncorrected is the closest it gets to the
  reference. `colorProfileSource sRGB` under KDE, or `srgb-clamp-mode off` under niri.
  _Amended 2026-09-04: what shipped under niri is mode `warm`, not `off` — no gamut clamp,
  the warmth carried as a CTM, gamma-hold's ramp at unity on DP-3 — and `niri-srgb-clamp.nix`
  seeds that mode when the file is absent. Monitor at brightness 16. The run is
  `measurements/2026-08-27/niri-warm-ctm/NOTES.md`._
- **The residual gap — 1.107× against 1.346× — is the panel** and is not addressable in
  software. §29.2 said this; it was filed as a narrow "wide-gamut content" limitation when it
  was in fact the entire problem.
- **The clamp keeps its value for accuracy work**, where sRGB really is the target. It should
  be a toggle, not a default.
- **KDE was never the variable.** It looked better because it happened to ship no correction.
  niri with the clamp off reaches the identical 1.107×, untested by eye and worth ten seconds.
