# Evaluating KDE Plasma as the colour-managed session

> **CLOSED 2026-08-27: the evaluation ran, and Plasma was then REMOVED.** Its answer was
> adopted rather than the compositor. KWin's advantage was shipping **no** gamut correction —
> niri reaches the identical state with the clamp off (§32 state C matched KDE to 0.0003 in x,
> measured a day apart) — and doing warmth as a **matrix**, which niri now does natively via
> `srgb-clamp` mode `warm`, measured 0.0005 in u'v' from the MacBook. Nothing was left to gain
> by keeping a second desktop. See
> `subsystems/window-management/2026-08-27_single-desktop-niri-only.md`, which also records
> what having one cost while it was installed.
>
> **Status as written: PLAN, nothing tested. Written 2026-08-26 after §37, before the session
> existed.**
> This is an evaluation, not a migration. The KDE session gets installed **alongside** niri and
> chosen at the login prompt; niri stays the default and nothing is removed. A migration
> decision comes after the tests below, not before.

## Why this is on the table

Four mechanisms were proposed for one user-visible report on 2026-08-26 — a dark green
terminal background reading teal, an Obsidian tan reading wrong — and **all four were measured
away** (results doc §35–§37). The report is unexplained. That alone is not a reason to change
compositor.

The reasons that hold up independently of the mystery:

1. **The warm layer can only ever be a gamma ramp here.** niri exposes `zwlr_gamma_control`
   and nothing else. The Mac reaches its lived white through two colorimetric layers — True
   Tone in the display pipeline, Night Shift computed in CIE xyY and composited through Core
   Image — and reaches it with **no gamma-ramp multiply anywhere**. KDE does night light
   inside a colour-managed pipeline. That is the structural difference, and it is not fixable
   in niri.
2. **The sRGB clamp is a patched fork.** It is a nixpkgs overlay patch whose store path is
   baked into `ExecStart`, so **a switch never activates it — only a login does**, and every
   niri version bump risks the hunks. On KDE the equivalent is an ICC profile chosen in
   display settings.
3. **Wide-gamut content is unreachable.** We render P3 at 1.004×, this panel tops out at
   1.107×, and niri has no colour-management protocol to carry a tagged image (§29.2).
4. **niri will not close this.** The maintainer's stated plan, verbatim, is *"wait for
   cosmic-comp to implement it, then copy from there"* — deferred to another project, no
   timeline. Verified independently: the shipped binary carries only
   `zwlr_gamma_control_manager_v1`, and no release through 26.04 mentions colour management.

**What is NOT a reason:** general sRGB accuracy. The clamp measures **ΔE00 1.00** against the
sRGB spec, better than this same panel driven by the Mac (2.76, §35). KDE will not beat that,
and if the evaluation is judged on that number it will look like a regression when it is not.

## What must keep working while we test

The session is for evaluation, so it has to be **usable enough to run the tests and get out**,
not to replace the desktop. Concretely:

- **The measurement harness must run unchanged.** `measure-server.py` serves a page and drives
  `spotread`; the browser is launched and fullscreened. `run-lg-session.py`'s `launch_browser`
  **focuses and fullscreens through `niri msg` and will not work under KDE.** Either fullscreen
  by hand there, or add a KDE path. Everything downstream (the page, the driver, `analyze.py`)
  is compositor-agnostic.
- **A terminal, a browser, and the sensor.** That is the whole functional requirement for the
  tests. Quickshell apps, the bar, workspace sets, the switcher and the slide are all expected
  to be absent or broken and **that is not a finding.**
- **Nothing is removed from the niri side.** If the KDE session is unusable, log out and pick
  niri. Confirmed 2026-08-26: `niri.desktop` carries `Exec=niri-session`, identical to what the
  greeter ran before it became a picker, so niri starts exactly as it always has.
- **The warm layer is inert under KDE and needs no gate.** `gamma-hold` is wired to
  `graphical-session.target`, which Plasma also reaches, so it will start there — but **KWin
  does not implement `zwlr_gamma_control`** (checked in the 6.7.4 binary: no match anywhere in
  the package), so it finds no manager to bind and does nothing. Two things follow: our ramp
  cannot contaminate a KDE measurement, and **KDE's night light is definitively not a gamma
  ramp**, which is the entire premise of test T2.
- **KWin's colour management is confirmed in the binary, not just the release notes:**
  `wp_color_manager_v1` is present in kwin 6.7.4. The mirror of the niri check, where only
  `zwlr_gamma_control_manager_v1` appears.

## Stem darkening: session-agnostic, and test it both ways

`my.desktop.fontRendering.stemDarkening.enable` sets `environment.sessionVariables.
FREETYPE_PROPERTIES`, which PAM puts in the environment at session start. **greetd uses PAM, so
this applies to a KDE session exactly as it does to niri — it is not a niri feature and not a
KDE feature.** It is currently `false`.

_**Settled 2026-08-27, and this section is now history.** Stem darkening is on with an
explicit curve, and it was decided without needing a KDE login at all — FreeType reads its
properties per process, so two terminals launched at once with opposing settings answer the
question inside one session. Two things below were also wrong: the toggle on its own measures
as doing nothing (the curve carries the whole effect), and stem darkening is session-agnostic
in a stronger sense than "PAM applies it to both" — it reaches Ghostty and nothing else, so
neither compositor's own text ever changes._

The original text and its cautions:

It has never been seen on, because it needs a rebuild **and** a full login, and the login has
not happened. **The KDE session is that login.** So this evaluation gets it for free, and the
two questions must not be confounded:

- Judge stem darkening **on the same compositor**, toggling it, not by comparing KDE-with-it to
  niri-without-it.
- Do not retune monitor sharpness (currently 80) until stem darkening has been seen. Thicker
  stems and edge enhancement buy the same apparent weight two different ways (§34).
  **Discharged: it has been seen, so sharpness is free to retune.**

## This plan does not start from scratch — follow `2026-08-20_compositor-color-landscape.md` §5

That document already surveyed KWin and wrote the side-session recipe. **Read its §5 before
running anything here.** The parts that change what we do:

**THE TRAP THAT WOULD INVALIDATE EVERY MEASUREMENT.** Atomic DRM properties persist until
something overwrites them, and **KWin is not guaranteed to reset a CTM it did not set**. Boot
Plasma with our clamp still programmed on the CRTC and every reading is KDE *on top of* our
correction.

**This is not hypothetical — it was checked on 2026-08-26 and the CTM is live on all four
CRTCs of card1**, decoding to the shipped clamp constants exactly. Logging into Plasma without
clearing it first would have produced exactly this contamination.

`tools/read-color-pipeline.py` was written for this and is the check to run. It reads the CTM blob off
every CRTC of every card (`DRM_IOCTL_MODE_GETPROPBLOB` needs no DRM master, and the card number
drifts across boots so nothing is assumed), decodes S31.32 sign-magnitude, and exits non-zero
if any CTM is programmed. It is verified in the only way that counts: it reads back the shipped
matrix bit for bit.

**The procedure, and writing the file is not enough:**

    echo off > ~/.config/niri/srgb-clamp-mode
    rm -f ~/.config/niri/srgb-clamp-response
    device-manager warmth-set 1.0 1.0 1.0                 # EVERY output, not just DP-3
    for o in DP-1 DP-2 DP-3; do                           # the re-arm: rebuilds each
      niri msg output $o off; sleep 1                     # surface, re-reads the mode
      niri msg output $o on;  sleep 2                     # file, forces a full modeset
    done
    python3 tools/read-color-pipeline.py                  # must report "safe"

**THE CTM IS NOT THE ONLY STAGE, and a first pass got this wrong.** With the clamp off and
the CTM confirmed clear on all eight CRTCs, `GAMMA_LUT` was **still carrying the warm ramp**
on two of them, and a CTM-only check reported "safe to measure". The tool was called
`read-ctm.py` and that name is exactly why the other stages went unread. It now reads CTM,
`GAMMA_LUT`, `DEGAMMA_LUT` and the NVIDIA vendor LUTs, and is named for what it does.

**The warm ramp needs clearing on every output, not just the one being measured.** A
per-output override (`warmth-set --output DP-3`) leaves the other outputs warm, and those
ramps persist into the next session exactly as the CTM does.

### Putting niri back afterwards

Nothing above is restored by logging back in — the mode file and the warmth state file are
both persistent, so a return to niri lands on an uncorrected, unwarmed desktop:

    echo warm > ~/.config/niri/srgb-clamp-mode                # the 24/7 mode; `clamp` is the accuracy toggle
    device-manager warmth-reset                           # back to the declared multipliers
    for o in DP-1 DP-2 DP-3; do niri msg output $o off; sleep 1; niri msg output $o on; sleep 2; done
    python3 tools/read-color-pipeline.py                  # expect the warm CTM, ramp at unity on DP-3

The off/on is the documented revival trick (results doc §17.1). **A VT switch does NOT re-arm**
— it reprograms properties but skips the full modeset — so logging out is not sufficient
either. Verify with the tool, do not assume.

**The profile:** DisplayCAL-py3, **profile-only, tone curve as measured, no embedded
calibration curves**, verified with the Rec.709 simulation recipe. Not a hand-built profile
from `RESPONSE_KNOTS` — that was this plan's first idea and §5 already specifies the tool.
Without a profile KDE falls back to the EDID, and §14.6 established this panel's EDID
overstates its gamut by **3.3×** — the exact mistake that leaves macOS rendering it at 1.053×
(§35.2). An unprofiled KDE would reproduce macOS's error, not test KDE.

**NVIDIA specifics that bias the result if ignored:** dithering on NVIDIA Wayland is active and
not controllable, with reported dark-tone artifacts — relevant because the report under
investigation is about dark colours. The hardware cursor goes uncorrected on the KMS-offload
path, so set **"prefer accuracy"** (which blocks direct scanout) before measuring.

**We would be producing the first public meter verification of KWin's ICC pipeline.** §5 found
none exists, and the loudest user thread claiming it "only reduces saturation" went unanswered.
Our §18 numbers are better evidence than anything published. That cuts both ways: there is no
prior art to check our result against, so T1 and T2 need the same discipline as §37 — run the
null case, and do not trust a number until a known-good input has been through the same metric.

**Route:** §5 gives two. We take the first — add the Plasma session at the greeter, one
relogin. The second (a second session on another VT via `dbus-run-session
startplasma-wayland`) stays available if we want niri alive at the same time. **Nested or
containerised KWin is invalid for measurement** — its pixels pass through niri and it cannot
program KMS.

## The tests

Each is a measurement or a specific observation with a stated outcome. Runs go under
`measurements/2026-08-26+/kde-*/` following the existing layout.

| # | Question | How | What settles it |
|---|---|---|---|
| **T1** | Does KDE + our ICC reach the accuracy the clamp does? | 43-patch sRGB set, warmth off, same sensor placement | vs the clamp's **1.00**. Parity is a pass; KDE need not win |
| **T2** | Does KDE's night light hold colour where our ramp does not? | Same set, KDE night light set to the lived white (0.4557, 0.4108) | Compare **to our warm run directly**, patch by patch. Do **not** score against the modelled ideal — §37.3 discredited it |
| **T3** | **Does the reported problem persist?** | Open the same terminal background and the same Obsidian pane, look | The actual goal. If it still reads teal on KDE, the compositor was never the cause and the migration case collapses to reasons 2–4 |
| **T4** | Does wide-gamut content finally work? | A P3-tagged image, colour-managed viewer | Renders past 1.004× or it does not |
| **T5** | Stem darkening on vs off | Toggle, same session, same text | Legibility, judged by eye. Then revisit sharpness 80 |

**T3 is the one that matters.** T1 and T2 are numbers; T3 is the thing that started this.

## Decision criteria, written before the data

- **T3 fixed** → migrate. Reasons 1–4 then have a demonstrated payoff and the cost is worth it.
- **T3 unchanged, T2 clearly better** → migrate on the warmth argument alone, but **keep
  looking for the T3 cause**, because it is then established to be outside the compositor.
- **T3 unchanged, T2 no better** → **stay on niri.** The remaining gap is wide-gamut content,
  which is real but narrow, and does not justify rebuilding a desktop.
- **T1 materially worse than 1.00 and not fixable by the profile** → stay, regardless of the
  rest.

## What migration would cost, if it comes to that

Recorded now so the decision is made with the number in view, not after.

- **Ports mostly intact:** the Quickshell apps (device-manager, disk-manager, nixos-manager,
  security-manager, Airlock). Quickshell is compositor-agnostic.
- **Rewritten or lost:** everything that speaks `niri msg` — per-display workspace sets, the
  quick switcher, the desktop slide, the Noctalia bar's workspace integration, the keybinds in
  `config.kdl`, `notification-jump`, the parking-output arrangement.
- **Deleted, and this is a gain:** the srgb-clamp patch and its overlay, `gamma-hold.c`, the
  warm-layer module, and the relogin-to-activate rule that goes with the patch.

## Related

- Results doc §35 (the Mac drives this panel worse than we do), §36–§37 (the warm-layer lead
  and its refutation).
- **`2026-08-20_compositor-color-landscape.md` — the prior decision this one revisits, and the
  source of the protocol.** Its §6 said stay on niri and listed three reopen conditions:

  1. Per-surface P3/HDR correctness becomes a requirement.
  2. **A side-session KWin measurement beats the finished clamp on glass.**
  3. Upstream niri ships colour management (watch cosmic-comp Epoch 3, ~2027).

  **Condition 2 is exactly what this plan executes**, so this is not a reversal of that
  decision — it is the test that decision asked for. Condition 3 is confirmed not met (§37.5
  and the maintainer's own words). Condition 1 is the wide-gamut gap, still open.

  Its §5 also records what migration costs at the workflow level, which the cost section above
  summarises: **Karousel is the only scrollable tiling on KWin and does not support multiple
  screens**, which rules out this setup's parking-output and per-monitor lane machinery
  outright. KWin has no typed IPC, no ext-workspace, no foreign-toplevel protocol.


## First KDE login, 2026-08-26 23:37 — an accidental but useful data point

The session came up. Three things were true at once, and the combination is what matters:

1. **The clamp CTM was STILL PROGRAMMED** on three CRTCs, reading back the shipped constants
   exactly. `tools/read-color-pipeline.py` caught it. KWin does its colour management in shaders and never
   touches the CTM property, so our correction sat underneath everything KDE drew. **The trap
   from §5 fired on the very first login**, which is the strongest possible argument for
   running the reader before every KDE measurement.
2. **The warm layer was absent.** `gamma-hold` failed ten times and hit its restart limit — no
   `zwlr_gamma_control` in KWin to bind to. Predicted, and now confirmed at runtime rather than
   by reading the binary.
3. **Stem darkening was live** for the first time, confirmed in kwin's process environment.

**The user's unprompted report in that state: "colors in my terminal are actually looking
good."**

That is: **sRGB clamp ON, warmth OFF, KDE compositing.** Not a measurement and not a
controlled comparison — the session was also unusable, so the observation is worth exactly what
an offhand impression is worth. But it is the first time in this investigation that the desktop
has been reported as looking *right*, and the variable that changed from the complaint state is
the warm layer being gone.

**This does not resurrect §36.** That was a specific mechanism — encoded-space scaling — and it
was tested and refuted (§37). This is a cruder possibility that was never actually tested:
**that the lived warm white is simply not what the user wants to look at**, independent of how
correctly it is produced. Every previous session assumed the 2764 K target was right because it
matched the Mac's measured lived state, and no one ever asked whether the desktop looks better
without it.

**Cheap test, no KDE required, do this before any more compositor work:**

    device-manager warmth-set --output DP-3 1.0 1.0 1.0   # look
    device-manager warmth-reset --output DP-3             # put it back

If unwarmed niri looks as good as unwarmed KDE did, the compositor was never the variable, T3
is answered before it is run, and the whole KDE question reduces to the wide-gamut argument
alone.

## First clean KDE session — and KDE's night light settles §36/§37 from outside

The gate worked: `XDG_CURRENT_DESKTOP=KDE` reached the systemd user manager, all six niri
services were skipped, plasmashell owned the desktop. Plasma also overwrites that variable, so
the F3 staleness worry was unfounded — the `Requisite=niri.service` hardening is insurance, not
a fix for an observed failure.

### KDE's night light is a gamma ramp, and it does exactly what ours does

**Correction to a claim made earlier in this document's process:** "KWin does not implement
`zwlr_gamma_control`, so KDE's night light is definitively not a gamma ramp." The first half is
true and the conclusion does not follow. `zwlr_gamma_control` is the **client** protocol, for
external tools like wlsunset. KWin declines to expose it and then programs the DRM `GAMMA_LUT`
itself.

Read off CRTC 101 with Night Light active (`Mode=Constant`, `NightTemperature=3100`), blue
channel:

| input | output | out/in **encoded** | light surviving |
|---|---|---|---|
| 1.0000 | 0.5782 | **0.5782** | 0.2937 |
| 0.5005 | 0.2894 | **0.5781** | 0.3174 |
| 0.2502 | 0.1445 | **0.5776** | 0.3605 |
| 0.1251 | 0.0720 | **0.5753** | 0.4321 |
| 0.0626 | 0.0353 | **0.5644** | 0.5294 |

**The encoded ratio is constant. The light-surviving fraction is not.** KDE multiplies the
encoded value — bit for bit the thing `gamma-hold.c` does, and the thing §36 proposed was a
defect.

**So §37's refutation now has independent confirmation.** The encoded-space multiply is not a
bug, it is what every implementation does: redshift's default, gammastep, wlsunset, ours, and
KWin's — a compositor with a full colour-managed pipeline available to it, choosing this anyway.
§36 should be considered closed rather than merely refuted.

### One migration argument is dead

The reasons listed at the top of this document included: *"The warm layer can only ever be a
gamma ramp here … KDE does night light inside a colour-managed pipeline. That is the structural
difference."* **That is false and is struck.** Both do the same arithmetic in the same place.

The surviving reasons are unaffected: per-surface wide-gamut correctness, deleting a patched
niri fork whose store path must be re-logged-in to activate, and niri having deferred colour
management indefinitely.

### What the user actually saw

The session reported as "looking good" was **our stale clamp CTM + KDE's night light at
3100 K**, with our own warm layer dead. Unwarmed niri with the same clamp was reported as still
wrong. Since the warmth mechanism is now known to be identical, the remaining differences are
the **temperature** (3100 K against our 2764 K) and whatever KWin's compositing does that niri's
does not. Neither has been measured.