# 2026-08-22_hardware-migration.md: moving to different hardware without losing this machine's config

_Snapshot: 2026-08-22. Status: **PLANNED, no hardware bought.** Written when a Strix
Halo (Ryzen AI Max+ 395) mini PC entered consideration as a small AMD-based node, with
the requirement that the NVIDIA work in this repo survive for a possible future NVIDIA
tower. The flake mechanics live in
[`../nixos-operations/reference/2026-08-22_multi-host.md`](../nixos-operations/reference/2026-08-22_multi-host.md);
this record is what migrates, what stays dormant, and what has to be audited. Edited in
place if the purchase happens._

## Scope

Portability's other records cover resurrection onto equivalent hardware
([`2026-08-19_machine-rebuild.md`](./2026-08-19_machine-rebuild.md)) and the road away
from Nix entirely. This one is the third sense: *different* hardware, same repo — a
second host built from the flake, with this tower's configuration kept dormant but
alive rather than deleted.

## Nothing is thrown away

The NVIDIA stack is feature modules gated on `my.*` options: `hardware/nvidia.nix`,
the Sunshine CUDA override, the parking-output cmdline force, the sRGB clamp. A host
that does not enable them builds without them; the modules, their git history, and
the `subsystems/` records (the EDID reflash saga, the runbooks, the design docs) all
stay. If an NVIDIA tower returns, its host file re-enables the same modules.

## What an AMD host makes unnecessary

Ceremony this repo carries specifically because of nvidia-drm and the two-GPU tower,
none of which an all-AMD single-chip host needs:

- **The dummy-plug EDID reflashing.** nvidia-drm refuses every mode absent from the
  sink's EDID; amdgpu honors custom modes, so a stream output is one config line.
- **The forced-connector parking output.** vkms virtual outputs worked when the iGPU
  rendered; the DP-1 cmdline force exists because NVIDIA's EGL could not share
  buffers with vkms. An AMD host can go back to vkms.
- **The GBM/GLX environment exports and the Sunshine CUDA rebuild.** Stock Sunshine
  encodes through VAAPI on AMD (HEVC and AV1 both, on RDNA 3.5).
- **The render-device PCI pin and the primary-GPU boot race.** One card, nothing to
  pin.
- **Connector-name instability.** HDMI-A-1/A-2 swap across boots here because two
  cards register in nondeterministic order; one card gives stable names, demoting
  the EDID-identity output matching from load-bearing to belt-and-suspenders.

## The audit: this tower's assumptions in shared files

The real migration work. Shared authored files that name this tower's hardware
inline, found 2026-08-22 (re-run the audit when the machine is real; the enumerator
audit habit from the invisible-outputs record applies):

- **`desktop/niri/config.kdl`** — connector names (DP-3, DP-1), the plug and TV EDID
  identity blocks, the render-drm-device PCI path, scale trios coupled to this
  tower's displays. Needs a per-host variant or host-conditional generation.
- **Device-manager defaults** — roles, expectedModes, parking, ddcDisplays all name
  this topology, but every one is already a `my.*` option: a host-file attrset
  override, no module edit.
- **`warm-layer` multipliers** — measured against this desk's LG and the MacBook
  reference; a different panel needs its own values (the meter is returned, so by
  dead reckoning per the color-management ladders).
- **Keybind and screencapture comments** name DP-1/DP-2 behavior; comments only,
  but they are the map others navigate by — update with the topology.
- **App-managed state** (sunshine.conf, Noctalia settings) is per-machine by nature
  and simply gets set up fresh on the new host, per the pairing runbook.

## Open questions for purchase day

- Per-host mechanism for shared authored dotfiles (the config.kdl question) — decide
  once, since keybinds and Ghostty config sit in the same boat if hosts ever diverge
  on them.
- Whether the new host streams to the MacBook (it can: VAAPI AV1/HEVC, same
  Sunshine/Moonlight stack, no plug ceremony on amdgpu) and whether this tower's
  stream output then retires.
