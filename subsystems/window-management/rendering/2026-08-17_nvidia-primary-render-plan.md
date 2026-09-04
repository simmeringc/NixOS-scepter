# NVIDIA-primary rendering: ending the cross-GPU compositing detour

**Status: EXECUTED 2026-08-18, one day after writing — §8 has the results. The flip is
live; the plan below is preserved as written. What actually landed is Path B upgraded:
the parking output is a forced connector on the 5080 itself, not the amdgpu HDMI.**

The machine has an RTX 5080 and composites its workspace on the Ryzen 9800X3D's Raphael
iGPU, an ~2-CU display adapter. This plan moves niri's rendering to the 5080 without
losing the workspaces plugin's hard isolation, which is the one thing the iGPU currently
buys us. The goal state: every pixel is rendered, composited, captured and encoded on
the big card, and no frame crosses PCIe to be shown on a monitor cabled to that same
card.

## 1. The problem, measured

All three numbers captured 2026-08-17 on the live session.

- **Every desktop frame crosses PCIe twice-ish.** niri renders on the iGPU
  (`config.kdl` pins `render-drm-device` to PCI `10:00.0`), but DP-3 scans out on the
  NVIDIA card. `nvidia-smi dmon -s t` on an idle workspace shows ~0.9-1.1 GB/s sustained
  PCIe traffic with spikes to 2.6 GB/s. An idle workspace should be near zero.
- **Games pay it in both directions.** A game renders on the 5080, its buffer goes to
  the iGPU to be composited, and the composited frame comes back to the 5080 for
  scanout. The round trip is invisible in benchmarks (games measure their own render
  time) and shows up as compositor latency instead.
- **The compositor hitches.** `journalctl` shows 67 libinput "event processing lagging
  behind / your system is too slow" warnings in the last two days, stalls of 20-73ms
  (one to four missed frames each). The iGPU's `gpu_busy_percent` oscillates 0 → 100 →
  0 at idle. Correlation, not proof: the window-management performance doc has an open
  "shell idle CPU, cause unknown" item that may be the same problem or a different
  one. The A/B in Phase 3 settles it.
- **Screen sharing is stuck on the weak encoder.** Sunshine must capture on the GPU the
  compositor renders on, so remote desktop encodes on the iGPU's VCN instead of NVENC,
  and AV1 encode is unavailable (`remote-desktop/2026-08-17_sunshine-design.md` §2a).

## 2. Why the pin exists (the constraint we must re-satisfy)

`config.kdl:56-67`: without the pin, niri's primary-GPU pick races nvidia-drm's module
load at boot; when it lands on NVIDIA, Virtual-1 fails to connect with
`NoSupportedRendererFormat`, because **NVIDIA's EGL shares no scanout-able buffer format
with vkms's linear-only planes**. Mesa on the iGPU happily renders linear, so pinning to
the iGPU made the parking output reliable (verified good on cold boot, 2026-08-09).

The workspaces plugin needs that parking output for hard isolation: niri's overview and
lane binds are strictly per-output, so hiding a workspace means moving its lanes to
a second output parked outside the reachable layout (`niri-desktops.nix` header).
Without it the plugin degrades to soft mode: all lanes visible, switching just scrolls.

**The insight this plan rests on:** hard isolation needs *a second output the renderer
can feed*. It does not need vkms. vkms was simply the cheapest second output when the
renderer was Mesa. Change the renderer and the right question is not "how do we keep
vkms" but "what second output can NVIDIA EGL feed".

## 3. Candidate paths, ranked

**Path A — retest vkms under NVIDIA-primary on the current stack.** The
`NoSupportedRendererFormat` diagnosis dates to 2026-08-09; niri is now 26.04 and
smithay's multi-GPU copy path has been moving. If a niri restart with the pin moved to
`pci-0000:01:00.0-render` now brings Virtual-1 up (smithay allocating linear on NVIDIA
GBM, or CPU-copying), we are done for the cost of one config line. Cheap to test, low
odds, test it first anyway.

**Path B — park on the iGPU's physical HDMI connector (the likely winner).**
`card1-HDMI-A-1` on the amdgpu device is disconnected and unused. DRM can force a
connector to report connected (`video=HDMI-A-1:1024x768@60e` on the cmdline, or
runtime via the connector's sysfs `status` for testing), giving a real output on a card
that has a **real Mesa renderer**. NVIDIA-primary + amdgpu-secondary is the
well-trodden smithay PRIME path (it is every NVIDIA laptop), unlike NVIDIA + vkms
which is nobody's configuration. The parking output becomes `HDMI-A-1`.
  - Bonus: the whole vkms-late systemd dance dies. A forced connector exists from
    boot; there is no module-load-after-niri ordering, no born-dead soft-mode window,
    no unrecoverable-session failure mode. The ~95s cold-boot soft-mode gap goes away.
  - Cost: the rename blast radius (§4), and confirming amdgpu honors the force with no
    EDID (kernel supplies a 1024x768 fallback mode for forced-on connectors; verify).

**Path C — patch niri/smithay to allocate linear for vkms outputs.** We already carry
a niri source patch (`niri-overview-ring.patch`), so this is in-repo precedent, and it
is the upstreamable fix. But it is compositor surgery to preserve vkms specifically,
and §2 established vkms is not the requirement. Only if A and B both fail.

**Path D — hard isolation without any second output.** Patch niri to scope overview
and binds to a lane subset. Frees us from virtual outputs permanently, and from
the xwayland-satellite scale coupling too. It is also a redesign of a niri internal
with upstream-divergence risk. Parked as the long-term correct shape, not this plan.

## 4. The rename blast radius (Path B's real cost)

`Virtual-1` is load-bearing by *name* across the repo. From `rg` on the day of writing:

| Consumer | What it does with the name |
|---|---|
| `niri-desktops/plugin/Main.qml:53`, `DesktopWindowsProvider.qml:21` | `parkOutput: "Virtual-1"` constant, the actual parking logic |
| `config.kdl:51` | positions Virtual-1 at 20000,20000 and pins its scale to DP-3's |
| `voxtype.nix` + OSD patch | **skips `Virtual-*`** when picking a monitor: an amdgpu parking output named HDMI-A-1 would NOT be skipped and the OSD-height bug returns |
| `fullscreen-focus.nix`, `wslayout.sh`, `opensnitch.nix`, `sunshine.nix` | assorted references, mostly comments and skip-lists |

The fix is to stop matching names: introduce one source of truth for "the parking
output" (a `my.desktop.niri.parkingOutput` option rendered into the plugin's settings,
config.kdl, and every skip heuristic). Do that refactor FIRST, while everything still
says Virtual-1, so the actual switch is a one-value change.

Two invariants transfer to any parking output, whatever its name:
- **Scale must match DP-3** (xwayland-satellite takes the smallest scale across all
  outputs for its one global Xft/DPI; `config.kdl:44-54`). The sunshine prep-cmd that
  flips scales during streaming must flip the new output too.
- **Position stays parked** outside the reachable layout (20000,20000 convention).

## 5. What flips downstream once rendering is on the 5080

- **Sunshine goes back to NVENC**: `adapter_name` → `pci-0000:01:00.0-render`,
  `encoder = nvenc`, and the `UnsetEnvironment` line in `sunshine.nix` is removed (the
  NVIDIA GBM env stops being poison and becomes correct). The `cudaSupport` override
  the remote-desktop design doc marked "should go" becomes load-bearing after all; do
  not remove it. AV1 encode returns as an option.
- **DP-3 becomes zero-copy**: composited frames scan out where they were rendered, and
  fullscreen games get a shot at direct scanout.
- **The sRGB clamp is untouched** (it programs NVIDIA KMS properties on DP-3, which
  never moved).
- **Idle power to verify, not assume**: the 5080 already burns ~21W driving scanout;
  compositing on it should be marginal, and the iGPU gets to sleep. Measure before/after.

## 6. Phases

**Phase 0 — evidence. DONE 2026-08-17** (numbers in §1). Remaining: capture a
before-baseline worth comparing against — `dmon` PCIe under (a) idle, (b) a 4K video,
(c) one game, plus the libinput-warning rate per day.

**Phase 1 — the cheap retest (Path A).** Move the `render-drm-device` pin to
`pci-0000:01:00.0-render` in a throwaway edit, restart the niri session, observe
whether Virtual-1 connects. Requires the user AT THE PHYSICAL KEYBOARD: a session
restart kills every window and any Moonlight stream. Never run this over the stream.
Revert is the same edit backwards; the pin is the only line that changes. If Virtual-1
connects: skip to Phase 3 with vkms kept.

**Phase 2 — the parking migration (Path B), landed while still iGPU-rendered.**
  1. Parametrize the parking output name (§4 refactor), everything still Virtual-1.
  2. Runtime-force `card1-HDMI-A-1` connected on a test basis (sysfs), confirm a mode
     appears and niri sees a second output. Do this in a controlled session, not
     mid-work: a new output appearing live will reflow the layout.
  3. Flip the parking output value to HDMI-A-1, cmdline `video=HDMI-A-1:1024x768@60e`,
     remove vkms + the vkms-late unit, reboot, verify cold-boot hard isolation (the
     thing vkms needed 95 seconds for) now exists from login.
  4. Soak one day. This state (iGPU render + amdgpu parking) is strictly better than
     current: same rendering, no late-load window.

**Phase 3 — the flip.** Pin `render-drm-device` to `pci-0000:01:00.0-render`. Restart
session at the keyboard. Verify: Virtual-1/HDMI-A-1 parking connects, workspaces hard
mode live, X11 apps correctly scaled, then A/B the §1 numbers (PCIe idle traffic
should collapse; libinput warning rate over a day; iGPU busy flat). If the stalls
survive the flip, they were never the GPU split, and the performance doc's open item
gets that data.

**Phase 4 — downstream.** Sunshine to NVENC (§5), update
`remote-desktop/2026-08-17_sunshine-design.md` §2a (its "NVENC cannot be used on this
machine" becomes dated truth), pairing runbook, config.kdl comments, and the
performance doc. Delete this plan's temporary baselines into the results.

## 7. Risks

- **A failed renderer pick is a lost session.** Both restarts (Phases 1, 3) happen at
  the physical keyboard with work saved. The revert is one line; greetd gives a fresh
  login either way.
- **Forced-connector behavior is assumed, not verified** (kernel fallback mode with no
  EDID on amdgpu). Phase 2.2's runtime test exists precisely to check it before
  anything depends on it.
- **The Virtual-* skip heuristics.** voxtype regressing to the OSD-height bug is the
  known one; the §4 refactor is the guard. Grep again before Phase 2.3 lands; new
  consumers appear (sunshine grew one this week).
- **NVIDIA-primary Wayland quirks** (cursor planes, VRR, xwayland-satellite on NVIDIA
  EGL) are a class of issue the iGPU pin has been shielding us from. The Phase 2/3
  split means any such breakage bisects cleanly to the renderer flip alone.

## 8. Results (2026-08-18, the night after writing)

The phases collapsed into one session because the live tests kept answering the next
question early.

**Phase 1 ran and Path A is dead.** With the pin moved to `pci-0000:01:00.0-render`,
niri 26.04 initialized the primary renderer on renderD129 and Virtual-1 failed exactly
as in the 2026-08-09 diagnosis: four `NoSupportedRendererFormat` connect attempts
(including the invalid-modifier retry), then permanently Disabled. The smithay copy-path
hope did not materialize.

**The payoff confirmed immediately.** Idle PCIe on the 5080 fell from the ~0.9-1.1 GB/s
sustained of §1 to 0-11 MB/s sampled — roughly two orders of magnitude. amdgpu
`gpu_busy_percent` reads 0 flat. The libinput-warning A/B needs a full day of soak and
is still open.

**Path B was tested live via sysfs and upgraded.** Forcing `card1-HDMI-A-1` (amdgpu)
worked — the kernel accepted the force, offered a 640x480 no-EDID fallback (not the
1024x768 the plan assumed; an explicit mode in the cmdline force was indicated either
way), and NVIDIA-primary niri connected it with zero format errors after a root
`udevadm trigger`. Then the better question got asked: the 5080 has three unused
connectors of its own. Forcing `card2-DP-1` also worked — nvidia-drm honors the DRM-core
force, offers 1024x768 as the top fallback mode, and niri connected it instantly. A
same-card parking output beats the amdgpu one on every axis: no cross-GPU path at all,
the motherboard HDMI stays free, and the iGPU can idle completely. That is what landed.

**Two live discoveries the plan missed:**

- **Hotplug works.** A connector forced on at runtime hotplugs into a running
  NVIDIA-primary niri cleanly. The entire class of vkms ordering problems (load-after-
  niri, born-dead sessions, the 95s soft-mode window) never existed for this design —
  the cmdline force is for having the output at login, not for correctness.
- **Auto-placement moves the real display.** With the parking output holding the only
  explicit position, a config reload auto-placed DP-3 NEXT TO it at 20683,0 instead of
  at origin. DP-3's position is now pinned to 0,0 in config.kdl.

**What landed (all in this repo, same night):**

1. `my.desktop.niri.parkingOutput` option (niri.nix), default `DP-1` — the §4 source of
   truth. Live-editable files (config.kdl, plugin QML, wslayout.sh, the colorpicker
   patch) carry the literal with a pointer comment; nix-side consumers read the option.
2. `video=DP-1:1024x768@60e` on the cmdline; vkms and the vkms-late unit deleted
   (niri-desktops.nix).
3. Every §4 consumer repointed. The prefix heuristics (`Virtual-*`) became exact-name
   matches — a prefix rule cannot tell parking DP-1 from real DP-3. The srgb-clamp
   revive script's filter was the sharp one: off/on-cycling the parking output would
   make niri evacuate the hidden workspaces onto DP-3 at every login.
4. voxtype's patch deliberately unchanged: its max-height pick cannot choose a 768-tall
   output over the 1440-logical panel. _Amended 2026-09-04: since changed. `voxtype.nix`
   passes `VOXTYPE_OSD_SKIP_OUTPUTS=${parkingOutput}` and the patch
   (`voxtype-osd-edge-anchor.patch`) takes a named skip list, so voxtype is an exact-name
   consumer like the rest._ The colorpicker patch got an exact-name skip;
   first-non-Virtual would capture DP-1 if it enumerates first after a reboot.
5. Sunshine to NVENC (§5 as planned): `UnsetEnvironment` removed from sunshine.nix,
   app-managed conf now `adapter_name = pci-0000:01:00.0-render`, `encoder = nvenc`,
   prep-cmd flips DP-1's scale (_today's seeded prep-cmd sets DP-2's position, not a
   scale_). cudaSupport override kept, now load-bearing. Runbook and
   design doc §2a amended. _Amended 2026-09-04: the conf is seeded, not only app-managed.
   `sunshine.nix` installs a `sunshine.conf` (output_name DP-2, adapter, nvenc, prep-cmd)
   whenever the file is absent or empty; Sunshine owns it from then on._

**Still open:** cold-boot verify of the cmdline force (needs the reboot), the libinput
warning-rate soak (§1 said 61-67/day on the iGPU; zero since the flip but only minutes
of data), idle-power measurement with the second head lit (multi-head NVENC/pstate
behavior is a known NVIDIA idle-power trap), and reverting the HDMI-A-1 sysfs test
artifact (clears itself on reboot regardless).
