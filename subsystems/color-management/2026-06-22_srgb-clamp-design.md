# 2026-06-22_srgb-clamp-design.md: the wide-gamut sRGB clamp on niri

> Design + decision doc, written 2026-06-22. **This document is the theory, not the status.**
> Track 2 was built through Phase 2 and verified at scanout: the Phase-0 probe (§6) confirmed
> NVIDIA 595 honors a legacy-set CRTC CTM, and the patched niri shipped the real §8 gamut
> matrix. The clamp was turned **off on 2026-08-12** — it works, but one fixed CTM
> flattens wide-gamut content along with the oversaturated UI. The patch has been live again
> since 2026-08-17 (`my.desktop.niri.srgbClamp.enable = true`), in mode **`warm`** since
> 2026-08-27: no gamut clamp, the warmth carried as a CTM. For what actually happened and
> what is live now, read [`2026-07-05_srgb-clamp-results.md`](./2026-07-05_srgb-clamp-results.md),
> §13 (the turn-off), §14 (the colorimeter restart) and §38 (the daily state). The math in §8
> and the panel data in §1 remain the reference and are unchanged.
> Host: `nixos` (RTX 5080 Blackwell, open modules, driver 595.80; niri 26.04 + Noctalia;
> LG "HDR 4K" wide-gamut panel on DP-3).

## TL;DR

A wide-gamut panel renders sRGB content oversaturated unless something maps sRGB into the
panel's native gamut with a **3×3 color matrix applied in linear light**. A 1-D gamma ramp
(what niri's night light uses) physically cannot do this.

- **niri cannot do this today and there is no software workaround that keeps niri.** Only the
  DRM master (the compositor) may program the GPU's color matrix; niri holds that master, has
  no color-management feature, and exposes no way in. This is kernel-enforced, not a config gap.
- **The hardware fully supports it.** This NVIDIA driver exposes a working KMS color pipeline
  (`DEGAMMA_LUT → CTM → GAMMA_LUT/REGAMMA`). The night-light gamma proves the pipeline is
  honored, not just advertised. So a correct, hardware-accelerated, desktop-wide clamp is
  physically achievable on this exact machine.
- **Three real paths**, in order of effort:
  1. **Monitor OSD sRGB mode** — free, hardware, works under niri *today*. Recommended first
     step (also validates the whole diagnosis). Manual, not declarative.
  2. **Patch niri to set the CTM** — the reproducible, declarative, niri-native build. Verified
     small/medium; no prior art exists, we'd be first. This is the "implement it ourselves" path.
  3. **Switch to Hyprland** — native `cm = srgb` + per-monitor ICC, a niri-like scrolling
     layout, and our NVIDIA setup is its blessed path. Lowest-effort *software* clamp, but it
     means leaving niri (and rebuilding the whole session: Noctalia, config.kdl, services).
- **Caveat that shapes the plan:** no wide-gamut clamp is empirically confirmed on driver
  **595** on *any* compositor. Validate early (steps 1 and the Phase-0 probe below) before
  investing in the full patch.

---

## 1. The problem

The LG panel (EDID name "LG HDR 4K", 27UP850 / 32UN880 class) is ~95% DCI-P3. Its measured
EDID primaries are well outside sRGB:

| primary | panel x / y | sRGB x / y |
|---|---|---|
| Red   | 0.680 / 0.315 | 0.640 / 0.330 |
| Green | 0.280 / 0.674 | 0.300 / 0.600 |
| Blue  | 0.152 / 0.050 | 0.150 / 0.060 |
| White | ~D65 (0.3125 / 0.329) | D65 |

When sRGB-encoded content is sent untouched, the panel lights its *native* (wider) primaries,
so reds/greens/cyans are more saturated than intended. The fix is to pre-compress sRGB into the
panel's gamut: `drive = inv(M_panel) · M_sRGB · sRGB` in linear light. Because both spaces share
D65, grays/whites are unchanged; only saturated colors move. (See the math appendix, §8.)

This was already proven on this host at the application level: `modules/features/dev/shell/ghostty.nix`
bakes exactly this matrix into Ghostty's palette, and it visibly corrects Ghostty while every
other app stays oversaturated. This doc is about doing it **desktop-wide**.

---

## 2. Why it's hard, and why the earlier GNOME/KDE attempts failed

- **A 1-D LUT can't gamut-map.** Night light (Noctalia → wlsunset → `wlr-gamma-control`) sets a
  per-channel gamma ramp. Reducing saturation requires cross-channel mixing, i.e. a 3×3 matrix.
- **niri has no color management.** It implements only `wlr-gamma-control` (1-D) and `max-bpc`;
  no ICC, no `wp_color_management_v1`, no CTM. Maintainer (YaLTeR, niri discussion #2458):
  *"Anything color management related I can only add after cosmic-comp does because I have
  neither hardware, nor time, to do it myself."* And cosmic-comp's CM is itself still in
  development (HDR tracking pop-os/cosmic-comp#1384, ICC request cosmic-epoch#411) — nothing
  shipped as of mid-2026. So there is **no near-term upstream niri path.**
- **No external tool can set the CTM while niri runs.** The CRTC `CTM` property is written only
  via ioctls flagged `DRM_MASTER`; `drm_ioctl_permit()` returns `-EACCES` to non-masters. There
  is exactly one master per device and niri holds it. DRM *leasing* could in principle scope a
  master to one CRTC, but the compositor must grant the lease, leases only advertise *non-desktop*
  outputs, and niri doesn't implement `wp_drm_lease` anyway. `ddcutil` talks to the monitor (DDC),
  not the GPU pipeline; `novideo_srgb` is Windows-only. **Conclusion: a clamp that keeps niri must
  come from niri itself.**
- **Past failures, for the record** (both now partly obsolete):
  - GNOME `sdr-native` (mutter 50): was a no-op on this NVIDIA host when tried.
  - KDE/KWin EDID source: blocked because sysfs EDID read empty. **This is no longer true** — with
    the open Blackwell modules + driver 595, the EDID (incl. colorimetry) now reads fine
    (`/sys/class/drm/card2-DP-3/edid`, 256 bytes). So KWin's EDID/ICC clamp would likely work now.

---

## 3. Key finding: the hardware can do it

`drm_info` on the live system shows the NVIDIA CRTC (card2, the monitor) exposing a full color
pipeline:

```
CRTC props: "CTM" (blob), "DEGAMMA_LUT" + "DEGAMMA_LUT_SIZE"=1024, "GAMMA_LUT" + "GAMMA_LUT_SIZE"=1024,
            "NV_CRTC_REGAMMA_LUT" + "NV_CRTC_REGAMMA_TF" {Default, Linear, PQ} + "NV_CRTC_REGAMMA_DIVISOR"
Plane props: "NV_PLANE_BLEND_CTM", "NV_PLANE_DEGAMMA_LUT", "NV_INPUT_COLORSPACE" {None, scRGB Linear FP16, BT.2100 PQ}
Connector:   "Colorspace", "HDR_OUTPUT_METADATA", "max bpc" [8..16]
```

Two facts make this decisive:
1. The open NVIDIA modules call `drm_crtc_enable_color_mgmt(..., has_ctm=true, ...)` and create
   the `NV_CRTC_REGAMMA_*` props — i.e. the CTM is real and intended for the compositor to drive.
2. At runtime `GAMMA_LUT` already holds a blob (set by niri for the wlsunset night light), which
   proves the NVIDIA color pipeline is **honored**, not merely advertised. (The standard DRM
   pipeline order is `framebuffer → DEGAMMA_LUT → CTM → GAMMA_LUT → scanout`.)

So the matrix has a home in hardware. The only missing piece is a master that programs it.

NVIDIA is also previewing the newer **DRM per-plane Color Pipeline API** against the open modules
on the **595.58.03** line (our driver family) — but that too is compositor-driven, so it doesn't
change the conclusion.

---

## 4. Options considered

| Option | Keeps niri? | Ready-made? | Works on NVIDIA 595? | Effort | Notes |
|---|---|---|---|---|---|
| **Monitor OSD sRGB mode** | ✅ yes | ✅ hardware | ✅ (bypasses GPU) | none | Manual OSD. Locks color-temp/gamma; brightness stays. ~94–100% sRGB, slightly warm. |
| **Patch niri → CTM** | ✅ yes | ❌ build it | unproven (probe first) | medium | Reproducible/declarative. We'd be first. Full plan in §6. |
| **Hyprland** `cm=srgb`/ICC | ❌ no | ✅ v0.55+ | ✅ (open modules = blessed) | medium (migrate) | Scrolling layout ≈ niri. Rebuild whole session. |
| **Sway** `color_profile icc` | ❌ no | ✅ 1.12 | likely (needs `WLR_RENDERER=vulkan`) | medium | i3-style tiling. Plain `srgb` does NOT clamp — need ICC or `--device-primaries`. |
| **KWin / Plasma 6.7** | ❌ no | ✅ most mature | ✅ (shader path) | low-med | EDID "Built-in" or manual ICC. Zone tiling only, not dynamic. |
| **GNOME 50 sdr-native** | ❌ no | ✅ (GNOME 50) | partial (was no-op here) | low | EDID-derived clamp. No real tiling. |
| **gamescope** `--sdr-gamut-wideness 0` | ⚠️ per-app | ✅ | buggy on niri+NVIDIA | n/a | Per-game only; not desktop-wide. Nested-mode CM is an open FR. |
| **Per-app CM** (Chrome/Ghostty) | ✅ yes | ✅ | ✅ | low | Partial — only the apps you configure. Ghostty already done; Firefox, the stronger browser option, was removed 2026-08-23. |
| **ddcutil** (DDC preset) | ✅ yes | ⚠️ | ⚠️ unreliable + risky | med | See §7.1 — *not* recommended for the gamut clamp on this LG. |
| **Wait for niri/cosmic-comp** | ✅ | ❌ | — | — | Blocked on cosmic-comp, which hasn't shipped CM. No timeline. |

Ruled out with certainty: any standalone CTM tool or DRM-leasing trick on niri (§2, kernel-enforced).

---

## 5. Recommendation

Two tracks plus an escape hatch:

- **Track 1 — do this now (zero risk, validates everything):** set the monitor to its sRGB
  Picture Mode (§7.2). If the oversaturation visibly disappears, the diagnosis is confirmed and
  you already have a correct hardware clamp that works under niri. Keep the GPU-side 3100K night
  light — it composes cleanly on top (panel handles gamut, GPU handles warmth; this is the only
  correct division of labor, since OSD sRGB mode locks the monitor's color-temp control).
  For many people, **this is the end of the story.**

- **Track 2 — the niri-native build (if Track 1's locked controls / non-declarative nature bug
  you, or you want GPU-side white-balance flexibility):** patch niri to program the CRTC CTM.
  Full plan in §6. This keeps your entire niri/Noctalia investment, is declarative/reproducible
  (fits the repo philosophy), and is plausibly upstreamable as a per-output `color-transform`
  option (distinct from the protocol CM that's blocked on cosmic-comp).

- **Escape hatch — Hyprland:** if you'd rather not maintain a Rust fork and the NVIDIA CTM proves
  flaky, Hyprland gives a supported native clamp with a niri-like scrolling layout. Cost: porting
  the whole session (Noctalia, config.kdl, the systemd user services, night light, wallpaper/
  colorscheme IPC) off niri. Bigger migration than it looks; only worth it if Track 2 stalls.

**Why not just switch compositors now?** Because the niri session here is substantial and bespoke
(`modules/features/desktop/niri/`), and the patch is small. Preserving niri is the better trade
*for this host* unless the patch hits a wall on NVIDIA 595.

---

## 6. Implementation plan — patch niri to set the CRTC CTM

Verified against niri **v26.04** source. The patch is **niri-only**; Smithay needs no changes
(niri already sets CRTC color props by calling drm-rs `ControlDevice` trait methods directly on
Smithay's `DrmDevice`; Smithay has no color API and doesn't need one). We are **not** blocked on
Smithay#1143 — that's the per-client *protocol* path; ours is a fixed per-output matrix.

### Phase 0 — empirical probe (do this before anything else)

The one unknown is whether NVIDIA 595 actually honors a CRTC CTM set the way niri sets gamma.
Prove it cheaply:

- Apply the **smallest possible CTM-only patch** (below) with an *obvious* test matrix — e.g.
  swap R↔B, or a strong 0.5× desaturation — and confirm niri's whole output visibly changes.
- If it changes: NVIDIA honors the CTM via the legacy `set_property` path; proceed.
- If it doesn't: direct-scanout is likely clobbering the legacy property → move to setting CTM
  inside niri's atomic page-flip request (`atomic_commit`, drm-rs supports it; niri already
  imports `AtomicModeReq`/`AtomicCommitFlags`). Re-test before continuing.

(A bare-TTY `modetest`/libdrm probe is possible but more work than the minimal patch, since
authoring a CTM matrix blob needs a small helper; the minimal patch doubles as the probe.)

**Result (2026-07):** probe passed. With the R↔B test matrix live, the whole niri output's reds
and blues swapped, so NVIDIA 595 honors the CTM via the legacy `set_property` path niri already
uses for gamma. The atomic-commit fallback is not needed. Phase 1 (real §8 matrix) is now live.

### Phase 1 — CTM only (the minimal increment)

Mirror the existing gamma plumbing in `src/backend/tty.rs`:

- **`GammaProps` (line 397)** → add a parallel **`CtmProps { crtc, ctm: property::Handle,
  previous_blob }`**.
- **`GammaProps::new` (props-by-name, `"GAMMA_LUT"` match at line 2605)** → a `CtmProps::new`
  that discovers the `"CTM"` CRTC property by name and asserts `ValueType::Blob`. (The
  `reset_hdr` / `ConnectorProperties::find(c"...")` pattern at line 3269 is the other template.)
- **`GammaProps::set_gamma` (lines 2640–2705)** is the literal template for **`set_ctm`**: swap
  the inline `#[repr(C)] struct drm_color_lut` for `#[repr(C)] struct drm_color_ctm { matrix:
  [u64; 9] }`, fill it with the 9 fixed-point entries, then the identical
  `drm_ffi::mode::create_property_blob(device.as_fd(), data)` → `device.set_property(self.crtc,
  self.ctm, property::Value::Blob(id).into())` → destroy-previous-blob dance.
- **Lifecycle — wire it into the *three* spots gamma already uses:** build `CtmProps` where the
  surface is created (~line 1321, store on `struct Surface` ~line 373 next to `gamma_props`);
  re-apply on session resume / VT-switch (~lines 690–704 — CRTC props reset on VT switch, so
  this hook is mandatory); and add a `pending_ctm_change` guard like `pending_gamma_change`
  (~line 2097) for the inactive-session case.
- **Config — `niri-config/src/output.rs`, `struct Output` (~line 51):** add a per-output field,
  e.g. `color-transform` / `ctm` taking 9 floats (knuffel `#[knuffel(child)]`), mirroring how
  `transform` / `variable_refresh_rate` are declared; add to `Default` + merge logic. Read it
  when constructing the surface. No new Wayland protocol or handler (it's config-driven, not
  client-driven), so `handlers/mod.rs` is untouched.

CTM-only applies the matrix in the framebuffer's (sRGB-encoded) space — "gamma-space" gamut
mapping. Visually close, slightly off in luminance/hue on saturated colors. Leaves `GAMMA_LUT`
free, so **night light keeps working untouched.** Good enough to ship as a first cut.

The fixed-point format is the easy thing to get silently wrong: `drm_color_ctm.matrix[9]` is
**row-major S31.32 sign-magnitude** (NOT two's complement) — magnitude in the low 63 bits, sign
in bit 63. Convert each float `v`: `((|v| * 2^32) as u64) & ((1<<63)-1)`, then `| (1<<63)` if
`v < 0`. The precomputed matrix and its 9 hex words for *this* panel are in §8.

### Phase 2 — linear-light correctness (optional, do only if Phase 1 looks off)

Apply the matrix in linear light by adding the surrounding 1-D LUTs (pipeline is
`DEGAMMA → CTM → GAMMA`):

- **DEGAMMA_LUT** = sRGB EOTF (encoded → linear), 1024 entries (the NVIDIA LUT size here). Reuse
  the existing `drm_color_lut` packer.
- **Re-encode (linear → sRGB)** = sRGB OETF. Two choices:
  - Put it in **`GAMMA_LUT`** — but that's shared with the night light, so you must compose:
    `GAMMA_LUT = night_light_ramp ∘ sRGB_OETF`, recomputed whenever either changes. More code.
  - Put it in **`NV_CRTC_REGAMMA_LUT`** (NVIDIA-specific, separate property) to leave `GAMMA_LUT`
    free for night light. Cleaner *if* the NVIDIA pipeline order puts REGAMMA after CTM as
    expected — verify empirically (the `NV_CRTC_REGAMMA_TF` enum and divisor add wrinkles).

### Phase 3 — package + wire + roll out

- **Overlay** (no cargoHash churn — a source-only patch doesn't touch `Cargo.lock`):
  ```nix
  nixpkgs.overlays = [
    (final: prev: {
      niri = prev.niri.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ./niri-ctm.patch ];
      });
    })
  ];
  ```
  `programs.niri` uses `pkgs.niri`, so overriding the attribute is enough. The nixpkgs def is
  `pkgs/by-name/ni/niri/package.nix` (`buildRustPackage`, `cargoHash` stays valid). Do **not**
  patch Smithay — that's a git dep vendored together and *would* force a new `cargoHash`.
- **Config:** set the `color-transform` field on the `DP-3` output in
  `modules/features/desktop/niri/config.kdl` to the §8 matrix.
- **Repo shape:** a new `my.desktop.niri.srgbClamp` option (gated, host-flipped in
  `modules/hosts/nixos-scepter.nix`) following the existing niri-module pattern; keep the patch file
  under `modules/features/desktop/niri/`.
- **Rollback:** drop the overlay line → next rebuild restores stock niri. Keep the Ghostty bake
  until the global clamp is confirmed, then revert it (the global clamp would otherwise
  double-apply to Ghostty). Validate at each phase before the next.

### Risks / open questions

- **Atomic vs legacy / direct scanout** (the main one — Phase 0 settles it). niri page-flips
  atomically *without* CTM in the request and sets gamma out-of-band via legacy `set_property`.
  That works for gamma incl. with direct scanout, but a strict atomic driver could drop a
  legacy-set property; if NVIDIA does, fold CTM into the atomic commit.
- **VT-switch reset** — must re-apply on resume (covered above).
- **Fixed-point format** — S31.32 sign-magnitude, row-major; wrong → silent bad colors.
- **NVIDIA REGAMMA** is vendor-specific; pipeline order needs empirical confirmation.
- **Multi-GPU** (AMD iGPU + NVIDIA) — niri's per-device gamma structure already handles this; the
  CTM code inherits it. Target the NVIDIA output only.
- **Empirical 595 gap** — nobody has confirmed a wide-gamut clamp on this driver on any
  compositor. Phase 0 is the gate.
- **Maintenance** — rebuilding niri from source (cargo, minutes per build) and rebasing the patch
  on niri updates. The `GammaProps` code has been stable; low but nonzero churn.

---

## 7. Fallbacks and related

### 7.1 ddcutil (DDC/CI) — why it's NOT the gamut answer here

Tempting (declarative, sets the monitor's own preset), but on *this* LG over DP it's unreliable
and carries real risk:

- This LG exposes **no `0x14` value `0x01` (sRGB)** — only 6500K/9300K/User1. The actual Picture
  Mode (incl. sRGB) sits on a reverse-engineered **vendor code `0x15`** (`setvcp 15 0F`),
  unverified on this model, requiring `--permit-unknown-feature`.
- Color writes are silently ignored unless the monitor is in a "Custom/User" color mode (LG
  firmware quirk).
- **Bricking risk:** rockowitz/ddcutil #419 bricked an LG of *exactly this "LG HDR 4K" class* via
  manufacturer-range writes (`0xF4` + `--i2c-source-addr 0x50` + `--noverify`). Never write
  `0xE0–0xFF`, never use `--i2c-source-addr`, never `i2cdetect`/raw writes on the monitor bus.
- LG doesn't officially support DDC/CI; DP tunnels it over the flaky AUX channel; NVIDIA may need
  `options nvidia NVreg_RegistryDwords=RMUseSwI2c=0x01;RMI2cSpeed=100`.

If ever wanted for **brightness** (not gamut), the NixOS enablement is clean:
`hardware.i2c.enable = true;` (loads `i2c-dev`, makes the `i2c` group, installs the uaccess udev
rule) + `pkgs.ddcutil`. But for the sRGB clamp, prefer the OSD (§7.2).

### 7.2 Monitor OSD sRGB mode (the Track-1 hardware clamp)

- Path: OSD joystick → **Settings → Picture → Picture Mode → sRGB**.
- Locks: color temperature, RGB gains, gamma, contrast, black level. **Brightness stays
  adjustable.** Accuracy ~94–100% sRGB, white point slightly warm (~6300–6750K vs 6500K).
- Composes correctly with the GPU-side 3100K night light (`noctalia-nightlight.nix`): panel sets
  gamut, GPU shifts white balance. No conflict.

### 7.3 Per-app color management (partial, complements any of the above)

- **Ghostty** — already done (palette baked with the §8 matrix).
- ~~**Firefox** — full CM: `gfx.color_management.mode = 1` + a display ICC describing the
  panel.~~ Not applicable since 2026-08-23: Firefox was removed
  (`subsystems/browsers/2026-08-23_chrome-only.md`). It was the stronger of the two browser
  options, and losing it makes this row weaker, not just shorter.
- **Chrome** — `--force-color-profile=srgb`, which was later found not to work on Wayland
  here. The per-app browser route is therefore untested-to-dead on this machine.

Useful where accuracy matters most (web photos) and harmless alongside a global clamp, but not a
desktop-wide solution on its own.

---

## 8. Math appendix

**Gamut-compression matrix** `C = inv(M_panel) · M_sRGB`, applied in linear light. Both spaces use
D65, so row sums = 1.000 → grays/whites are preserved (identity); only chromatic values move.

```
C =
   0.882168   0.133331  -0.015499
   0.037489   0.940549   0.021961
   0.014037   0.069634   0.916329
```

**As `drm_color_ctm.matrix[9]`** (row-major, S31.32 sign-magnitude u64; note entry [2] has the
sign bit set):

```
[0] +0.882168  0x00000000e1d5c98a    [1] +0.133331  0x000000002221fc6f
[2] -0.015499  0x8000000003f7c5f9    [3] +0.037489  0x000000000998e8e9
[4] +0.940549  0x00000000f0c7d810    [5] +0.021961  0x00000000059f3f07
[6] +0.014037  0x000000000397e7a4    [7] +0.069634  0x0000000011d38686
[8] +0.916329  0x00000000ea9491d6
```

`M_*` is the standard primaries→XYZ matrix (Bradford-free, white-scaled). Panel primaries from
`/sys/class/drm/card2-DP-3/edid`: R 0.680/0.315, G 0.280/0.674, B 0.152/0.050, white D65. The 1-D
DEGAMMA/REGAMMA LUTs (Phase 2) are the sRGB EOTF and its inverse over 1024 entries. The exact
recompute script lived at `/tmp/ctm.py` during the session that produced this doc; recompute if
the panel or the sRGB target ever changes.

---

## 9. References

- niri color-management stance: niri-wm/niri discussion #2458; cosmic-comp#1384, cosmic-epoch#411.
- DRM master / CTM permissions: `drivers/gpu/drm/drm_ioctl.c` (`DRM_MASTER`, `-EACCES`),
  kernel DRM-UAPI docs; `drm_color_ctm` ABI (S31.32 sign-magnitude).
- niri source (v26.04): `src/backend/tty.rs` (`GammaProps` 397, props-by-name 2605, `set_gamma`
  2640–2705, `reset_hdr` 3269, resume 690–704, surface build 1321), `niri-config/src/output.rs`,
  `src/protocols/gamma_control.rs`. nixpkgs `pkgs/by-name/ni/niri/package.nix`.
- NVIDIA open modules: `drm_crtc_enable_color_mgmt(has_ctm=true)`; DRM per-plane Color Pipeline
  API preview on 595.58.03 (NVIDIA developer forum).
- Hyprland CM: hyprwm/Hyprland#9064, PR #12711 (ICC, v0.55.0, 2026-05-09); Hyprland Nvidia wiki.
- Sway/wlroots: Sway 1.12 `output color_profile`; wlroots 0.20 color management.
- KWin: Plasma 6.1 (EDID "Built-in") / 6.0 (ICC) / 6.7; zamundaaa color blog.
- GNOME 50 sdr-native (Phoronix / mutter).
- ddcutil + LG: ddcutil.com (displayport, faq, i2c); rockowitz/ddcutil #419 (bricking); LG OSD
  manuals (27UP850 / 32UN880).
- This host's earlier work: `modules/features/dev/shell/ghostty.nix` (per-app bake),
  `modules/features/desktop/niri/noctalia-nightlight.nix` (GPU 3100K night light), and the dropped
  GNOME/KDE clamp attempts in git history (commits `69d5e4b`, `3452621`).
```
