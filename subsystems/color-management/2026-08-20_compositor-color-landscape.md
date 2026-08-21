# 2026-08-20_compositor-color-landscape.md: options beyond the niri clamp

Written the day the corrected meter closed the measurement loop (results doc §18), to
answer the operator's question in one place: would Hyprland, Omarchy, or KDE Plasma do
this better, and should the tiling workflow move. Research is as of 2026-08-20, from
primary sources (release notes, compositor source, maintainer statements); key links at
the end. The decision is at the end too, with the conditions that would reopen it.

## 1. Where this stack stands

Clamp + white fold live and measured under a credible spectral correction: mean ΔE00
1.13, max 1.89, 0/24 patches over 2.0, white Δu'v' 0.0019 from D65 (§18.3). Remaining,
in order of size:

1. **Green/yellow OETF residual** (§17.5): the pipeline re-encodes with the sRGB curve,
   the panel decodes ~2.2. Fix known — GAMMA/DEGAMMA from the measured response —
   worth roughly half the residual. Patch change + rebuild + relogin.
2. **The matrix ceiling.** A 3×3 + 1D LUTs cannot correct channel crosstalk or
   hue-dependent primary error. Community numbers put matrix pipelines at mean ΔE00
   ~0.5–1.5 on a well-behaved IPS and 3D-LUT pipelines at ~0.3–0.7. We are inside the
   matrix band; the Mac reference (0.73) is at its floor.
3. **Per-surface color, permanently.** One CTM covers the whole display, so P3-tagged
   content is clamped to sRGB along with everything else (§13). macOS keeps both;
   on Linux today only KWin does.
4. **Contrast** 698:1 vs mini-LED. Not fixable (§16), not investigated further.

## 2. Upstream niri: nothing before ~2027

The dependency chain is explicit in the maintainers' own words: Smithay ships its
Vulkan renderer first, then color management (the Smithay author is building it
himself and discourages external contributions), then cosmic-comp ships HDR (System76
roadmap: Epoch 3, roughly 2027; ICC is on no roadmap), then niri copies it. YaLTeR
restated "after Cosmic/Smithay implements it" on 2026-07-22. No niri release through
v26.04 ships anything color-related, and a CTM discussion (#3622) upstream was met
with skepticism — nothing upstream contemplates the CTM as a correction path. Our
patch stays necessary.

A fork ecosystem exists (niri-spicy / losnoco: wp-color-management, HDR, Vulkan, KMS
plane color pipelines on 6.19+ kernels), but the new kernel color-pipeline API is
AMD-first; NVIDIA support is a 595.58.03 preview and official only from driver 610.
Not a path for this host today.

## 3. Hyprland: the machinery exists, and it would not have saved us

- `cm = srgb` (the default) defines the *compositing target* and never models the
  panel. On this LG it would leave sRGB content exactly as oversaturated as stock
  niri. It solves "wide content on an assumed-sRGB panel", not our problem.
- `cm = edid` is the only mode that models the panel — by trusting EDID chromaticity
  verbatim. This panel's EDID overstates its gamut 3.3× (§14.6.2), so the mode would
  over-correct roughly 3×: the same failure our §8 matrix had, baked into a config
  value. Hyprland's own wiki annotates it "known to be inaccurate".
- No config field accepts measured primaries. The one vehicle for measurement is
  per-monitor ICC (since 0.55, 2026-05): an lcms-built 33³ LUT in shaders plus vcgt
  to the KMS GAMMA_LUT. It would carry our matrix, white, and OETF fix in one file —
  but ICC mode disables per-surface handling (wide-gamut-aware clients get treated as
  sRGB), is documented incompatible with HDR, and the subsystem is months old with an
  open low-priority tracking issue. hyprsunset's night light is a CTM applied to
  gamma-encoded values with no DEGAMMA — cruder than our linear pipeline.

Verdict: a migration swaps a measured, verified KMS pipeline for a younger shader one
and a large workflow rebuild, for no accuracy gain we could demonstrate.

## 4. Omarchy: nothing to learn on color, one thing on shells

Omarchy 4.0 (Arch + Hyprland) configures no color management at all — no `cm_*`, no
ICC, night light shipped inert — and targets factory-calibrated Apple/ProArt-class
displays, which is why its users rarely surface the problem. Its 4.0 release did
rebuild the entire desktop shell on Quickshell (their own shell, not Noctalia).
Noctalia v5 itself now supports Hyprland, Sway, and six other compositors besides
niri, and CachyOS ships niri+Noctalia as a supported edition. The stack shape here is
becoming mainstream; nobody in it has solved panel accuracy.

## 5. KDE Plasma: the real endgame, with an evidence gap

Architecture: per-output ICC applied as a full 3D-LUT pipeline including vcgt,
per-surface conversion (sRGB and wide-gamut/HDR apps simultaneously correct), ICC+HDR
together since 6.7, night light as in-pipeline white-point adaptation, no uncorrected
direct-scanout hole, shader-based so it runs on NVIDIA. sRGB content is deliberately
decoded as pure gamma 2.2 — the same choice our §17.5 fix makes.

The caveats, all confirmed 2026-08-20:

- **Nobody has published a meter verification of KWin's ICC pipeline.** The loudest
  user thread claims it "only reduces saturation" and went unanswered. Our §18
  numbers are better evidence than anything public for KWin. Migrating means
  producing the first verification ourselves.
- **NVIDIA specifics:** dithering on NVIDIA Wayland is active and not controllable,
  with reported dark-tone artifacts; the hardware cursor goes uncorrected on the
  KMS-offload path (use "prefer accuracy", which blocks direct scanout); the new
  kernel colorop offload needs driver 610.
- **Text:** since Plasma 6.2 KWin blends in encoded gamma 2.2 (the linear-blending
  era that thinned text was 6.0–6.1) and 6.3 made fractional scaling pixel-snapped —
  SDR text is at parity with niri. Every recent "HDR ruined my fonts" report is
  NVIDIA scanout-side. Our KMS path remains the more conservative text pipeline: no
  per-pixel shader touches the frame, and §18's grays show the correction leaves
  neutrals alone.
- **Workflow:** the only scrollable tiling is Karousel, a KWin script that does not
  support multiple screens — which rules out this setup's parking-output and
  per-monitor lane machinery. KWin has no typed IPC (`niri msg` becomes generated
  JS over DBus), no ext-workspace, no foreign-toplevel protocol. Noctalia has a real
  but degraded KWin backend. Every plugin written against the niri event stream would
  be rewritten against a weaker substrate.

### Testing KWin without migrating

A valid test requires KWin owning the panel end to end. Two routes: add the Plasma
session at the greeter (one relogin), or keep niri alive and start a second session
on another VT (`dbus-run-session startplasma-wayland` from a console login; logind
hands DRM master to the active VT). Nested or containerized KWin is *invalid* for
measurement: its pixels pass through niri and it cannot program KMS. Trap: atomic
DRM properties persist until overwritten and KWin is not guaranteed to reset a CTM it
did not set — before metering under Plasma, set the clamp mode file to `off` and
re-arm, or read the CTM blob off the CRTC (§17.2 method) and confirm identity.
Profile with DisplayCAL-py3, profile-only, tone curve as measured, no embedded
calibration curves; verify with the Rec.709 simulation recipe.

## 6. The decision (2026-08-20): stay on niri

The finished clamp is within reach of its ceiling, the ceiling is at the Mac's own
number for sRGB content, text is safest on the current path, and the tiling workflow
does not port. Reopen this only if one of these becomes true:

1. Per-surface P3/HDR correctness becomes a requirement (KWin is the answer today).
2. A side-session KWin measurement (§5 recipe) beats the finished clamp on glass.
3. Upstream niri ships color management (watch cosmic-comp Epoch 3, ~2027).

## Sources

- niri: github.com/niri-wm/niri discussions #1128, #2458, #3622, #4311; releases
  v25.08–v26.04. Smithay PRs #982, #1143. COSMIC roadmap: system76.com blog,
  2026-02-04.
- Hyprland: wiki.hypr.land (Monitors, hyprsunset), source `Monitor.cpp` /
  `ICC.cpp` / `cm_helpers.glsl` at 8d50be06, releases 0.47–0.56.2, PR #12711 (ICC),
  PR #12094 (gamma 2.2 vs sRGB), issue #9064 (CM tracking).
- Omarchy: github.com/basecamp/omarchy v4.0.0 release notes, manual (monitors
  chapter), repo grep at ed7bae4. Noctalia: github.com/noctalia-dev/noctalia-shell.
- KWin: zamundaaa.github.io (HDR/CM parts 4–6, profiling how-to 2024-07-16,
  brightness 2025-03-31), Plasma 6.2–6.7 announcements, bugs 500019, 508791, 511007,
  516989, KDE Discuss #39051, #28969. DisplayCAL-py3: github.com/eoyilmaz.
- Karousel: github.com/peterfajdiga/karousel (README limits). kdotool:
  github.com/jinliu/kdotool.
