# 2026-08-17_pairing-runbook.md: pairing a Moonlight client

The mechanical procedure for getting a Moonlight client onto this host. Dated by when it
was first written; edited in place to stay true, so expect amendments here rather than a
successor beside it. What was built
and *why* is [`2026-08-17_sunshine-design.md`](./2026-08-17_sunshine-design.md); this is the
how.

Sunshine's web UI has already renamed one of these fields once, so expect to correct this
file rather than append to it.

---

## 0. Prerequisites

Both machines on the same tailnet, and this host awake and logged into a graphical session.
Sunshine is a user service wanted by `graphical-session.target`: it wakes nothing and starts
no session of its own.

## 1. Join the tailnet

One interactive browser login per machine. Node identity then persists in
`/var/lib/tailscale` across reboots and rebuilds, so this is not repeated.

```bash
sudo tailscale up      # prints a URL to authorize
tailscale status       # peers and their 100.x addresses
```

Then, in the Tailscale admin console, **turn off key expiry for this node.** Keys expire
after 180 days by default. If that fires while away from the machine, remote access dies and
the fix needs physical access.

On the Mac: install **Tailscale** and **Moonlight**, both from the Mac App Store, and sign
Tailscale into the same account.

## 2. Set the web UI login

In a browser **on this machine**, not from the client:

```
https://localhost:47990
```

The certificate is self-signed, so the browser will object. Doing this locally is also what
sidesteps any question about whether Sunshine treats a `100.x` address as LAN or WAN for its
own origin check.

Set a username and password on first visit. These are Sunshine's own credentials, stored in
`~/.config/sunshine/`, unrelated to any system account.

## 3. Pick the display — required, and the step that gets skipped

**Configuration → Audio/Video → "Display Id" → set it to the string `HDMI-A-1`** (or
`DP-3` while the dummy plug is not seated — the live interim, below).

Not a number, despite what the field's help text says. The reasoning is in the design doc
§4; the short version is that the help text is stale X11 boilerplate and the wayland
grabber matches by output name first.

`HDMI-A-1` is the dedicated stream output, shaped 3456x2234 — the 16" MacBook Pro's full
panel, notch rows included, so a session is 1:1 pixels with no letterboxing and never
touches the LG. The physical notch occludes the streamed desktop's top-center strip
(Noctalia's center bar widgets); accepted for the extra space. The same output was built
on DP-2 earlier on 2026-08-18 and moved to HDMI-A-1 that evening, because the only 4K120
dummy plugs made are HDMI 2.1 (§3d).

It is a separate desktop, not a mirror: pull work over with
`niri msg action move-workspace-to-monitor-right`, or slide the pointer across DP-3's
right edge during a session.

**HDMI-A-1 must have the dummy plug seated in the physical port (§3d).** A bare forced
connector
alone comes up at 1024x768: nvidia-drm refuses any mode above the no-EDID default on a
sinkless connector (DP has no link training to run, HDMI above 340 MHz has no SCDC sink
to handshake — both verified refused live, design doc; the 2026-08-18 reboot confirmed
the cmdline mode falls back the same way). The plug provides the EDID and link endpoints
and the mode question evaporates; the seating procedure is §3d. If the stream output
reads 1024x768 in `niri msg outputs`, the plug is
missing or unseated; a session on it is a 512x384-logical desktop smeared across the Mac
panel (seen live 2026-08-18, first client connect).

**Until the plug is seated, use the DP-3 mirror: `output_name = DP-3`, and empty the
prep command** (`global_prep_cmd = []` — it only moves the stream output, which a mirror
session never touches). This is the live configuration as of 2026-08-18 and it is verified end
to end: LG selected, hevc_nvenc at a client-set ~84 Mbps, audio, no capture errors. The
costs are the known mirror costs, minus one: the stream letterboxes on the Mac panel,
but the retired per-session scale dance stays retired — the LG streams at its normal
scale and a session touches nothing, so nothing can stick on disconnect. On the client,
keep Moonlight at native resolution and accept the bars — the §3b rule against
requesting less than the capture resolution applies doubly against a 4K capture.

Skipping this is the single likeliest reason a client connects and sees a blank grey
rectangle: the default pick is the desktops parking output, the invisible 1024x768
connector (`DP-1` since 2026-08-18, vkms `Virtual-1` before), because it can enumerate
before the real panel.

## 3a. Pick the GPU

**Configuration → Audio/Video → "Adapter Name" → set it to `/dev/dri/by-path/pci-0000:01:00.0-render`.**

That is the **RTX 5080**, the card niri renders on since 2026-08-18
(window-management/2026-08-17_nvidia-primary-render-plan.md). Use the by-path symlink
rather than `renderD129`: node numbers are assignment-order dependent and swap between
boots, and this is the same identifier `config.kdl` uses to pin niri's renderer, so the
two move together.

Capture buffers have to be importable by the compositor, so this field must always name
the GPU `config.kdl` pins `render-drm-device` to. Before 2026-08-18 that was the AMD iGPU
(`pci-0000:10:00.0-render`) so the vkms parking output could connect, and capture ran on
the iGPU's VCN with NVENC unreachable. With rendering on the 5080, capture and NVENC
encoding sit on the same card.

Leaving the field empty is not "use the sensible GPU", it is "auto-detect", and the
auto-detection walks `/dev/dri/card*` taking the first card with a connected connector.
The parking output always reports connected, so the walk can resolve to the wrong card;
in the vkms days that meant GBM failing against the session's NVIDIA backend and a black
screen. Keep it pinned.

### The two failure modes, and how to tell them apart

Both present identically to the user — **client connects, audio plays, input works, screen is
black** — because audio and input never touch the capture path. The logs distinguish them.

**Wrong GPU relative to niri.** Sunshine says `[wayland] Frame capture failed`, and niri
says the real cause:

```
journalctl --user -u niri -n 50 | grep -i screencopy
  WARN niri::handlers: error rendering for screencopy: error rendering to screencopy dmabuf
    1: Failed to convert between dmabuf and EGLImage
```

That is the compositor refusing a buffer from the other card. Fix: point `adapter_name` at
the GPU config.kdl pins (the 5080 since 2026-08-18).

**GBM environment mismatched to the allocation card.** Sunshine says:

```
Error: [wayland] Failed to create GBM device
Error: Failed to initialize GBM
```

`hardware/nvidia.nix` exports `GBM_BACKEND=nvidia-drm`, `__GLX_VENDOR_LIBRARY_NAME` and
`LIBVA_DRIVER_NAME` session-wide. With capture on the NVIDIA card those are correct and
the module no longer unsets them. This error appearing again means adapter_name points at
the AMD card while the NVIDIA env is set: either fix adapter_name (§3a) or, if rendering
deliberately moved back to the iGPU, restore the `UnsetEnvironment` line in sunshine.nix.

Save, then restart so the new config is read:

```bash
systemctl --user restart sunshine
```

Confirm it took:

```bash
journalctl --user -u sunshine -n 50 | grep -E 'Screencasting|Selected monitor|encoder'
```

Expected: `Selected monitor [... - HDMI-A-1]` carrying whatever make and model the dummy
plug's EDID claims, three `nvenc` encoders, and **no GBM errors**. If it says `DP-1` (or
`Virtual-1` historically), §3 did not save.

Both settings live in `~/.config/sunshine/sunshine.conf`. With the dummy plug seated
(the target state) it reads:

```
output_name = HDMI-A-1
adapter_name = /dev/dri/by-path/pci-0000:01:00.0-render
encoder = nvenc
global_prep_cmd = [{"do":"/run/current-system/sw/bin/niri msg output HDMI-A-1 position set 2560 0","undo":"/run/current-system/sw/bin/niri msg output HDMI-A-1 position set 20000 22000"}]
capture = wlr
```

Without the plug (live since 2026-08-18), the mirror interim differs in exactly two
lines: `output_name = DP-3` and `global_prep_cmd = []`. Plug day puts both back, under
the new name, as part of §3d step 6.

`capture = wlr` pins the wlr-screencopy grabber. Without it Sunshine probes every capture
backend at each startup, and the xdg-desktop-portal probe pops a "Share Screen" consent
dialog on the desktop at every restart, login, and reboot; cancelling it is what the
`[portalgrab] ... response code: 2` startup error was. The portal path loses to
screencopy here anyway, so nothing is given up by pinning.

They are app-managed rather than declared in Nix, so a config reset loses them and the host
goes back to a black screen. If that happens twice, declare them via
`services.sunshine.settings` and accept losing web UI configuration (design doc §2).

## 3b. Client-side settings, and the one that is counter-intuitive

In Moonlight on the Mac:

- **Resolution: native (3456x2234), the full-panel option, not "excluding notch".** That
  is exactly the stream output's mode, so neither side scales anything: capture, encode, and display
  are all 1:1. The general rule
  stands if the shapes ever diverge again — never request less than the capture
  resolution, because Sunshine downscales before encoding and smears text (2560x1440
  against a 4K capture was materially harder to read).
- **Bitrate: 80-100 Mbps.** The default negotiated 7.3 Mbps, which is what "the resolution is
  bad" actually looks like. Sunshine's own `Maximum Bitrate` is 0, so the client is the only
  limiter.
- **FPS: 60. Codec: HEVC.** AV1 became available when encoding moved to the 5080's NVENC
  (2026-08-18); the iGPU's VCN had no AV1 encode entrypoint. HEVC remains the tested
  default. 120 is available after plug day if the HDMI plug trains FRL (§3d), and the
  bitrate goes up with it: Moonlight estimates about 100 Mbps at 3456x2234@120.
- **macOS display setting: Default (1728x1117), not a "More Space" mode.** This is the
  Mac side, not Moonlight's. Default is a true 2x of the panel, so the stream lands 1:1;
  a More Space mode makes macOS render 3456 -> 3840 and resample back down to the panel,
  which costs sharpness and buys nothing (the window fills the panel either way, so the
  UI is the same physical size in both).

## 3c. Scale and position — all static now, except one prep command

Scale needs no per-session dance anymore. The stream output is permanently scale 2.0 in
config.kdl, which makes it 1728x1117 logical — exactly the 16" Mac's native point resolution, so UI
arrives at native Mac size with nothing resized anywhere. DP-3 stays at 1.5 and the LG is
never touched by a session. xwayland-satellite's global Xft/DPI follows the smallest scale
across outputs, which remains DP-3's 1.5 (the stream output's 2.0 never wins that
comparison), so X11 apps are unaffected.

What remains session-scoped is *position*. Moonlight sends relative pointer motion, so the
cursor can only enter it by sliding across a shared edge — but an always-adjacent
invisible output would eat the cursor at the desk. The one `global_prep_cmd` in
`sunshine.conf` snaps it adjacent to DP-3 (2560,0) when a session starts and re-parks it
(20000,22000) on quit. Same caveat as ever: the undo fires on **app quit**, not on
disconnect — a session left merely disconnected keeps it adjacent, which is invisible
and harmless, unlike the old scale flip. In the mirror interim this command is emptied:
a mirror session positions nothing.

What that adds up to on the client is real parity rather than a close approximation:
3456x2234 at scale 2.0 is 1728x1117 logical, which is exactly the point space macOS uses
by default on a 16" panel. Capture, stream and display are all 3456x2234, so the chain is
integer at every stage and a line of text lands at the physical size it would in macOS.

**The one residual is XWayland.** xwayland-satellite publishes a single global Xft/DPI
taken from the smallest output scale, which stays DP-3's 1.5, so an X11 client draws a
1.5x buffer that niri then upscales by 2.0 on this output: right physical size, soft
edges. Native Wayland apps are exact. Steam is the only X11 client in this config
(niri-xwayland.nix), so this is close to theoretical. The lever if it ever bites is
Steam's own `-forcedesktopscaling 2`, untested here.

`niri msg output` changes are temporary and never written to niri's config, so a bad value
cannot outlive a restart.

The old mirror mode's scale dance (DP-3 and DP-1 flipped 1.5 -> 2.0 per session, in
lockstep for the Xft/DPI reason above) is retired with the mirror itself; git has the old
prep commands if mirroring ever comes back.

## 3d. Plug day

Two parts and one rename. The stream output moves from DP-2 to HDMI-A-1, because every
4K120 dummy plug made is HDMI 2.1 while DP plugs stop at 4K60 (design doc §5). HDMI-A-1 is
the 5080's only HDMI port and the VIZIO had it, so the TV moves to a DP port on an active
adapter and gives the port up.

**The parts.**

- **A 4K120 HDMI 2.1 dummy plug** for HDMI-A-1. The floor is what makes this safe rather
  than a gamble: if it only trains as HDMI 2.0 (TMDS, 18 Gbps), 3456x2234@60 still fits at
  about 11.5 Gbps, so the failure case is the 60 Hz a DP plug would have given, for the
  same money and one fewer part.
- **An active DP-to-HDMI adapter** for the TV (Plugable, ordered 2026-08-18). Active, not
  passive: passive depends on the GPU exposing DP++ dual-mode, which NVIDIA does not
  document for the 50-series. Uni-directional is correct, DP source to HDMI sink. An
  "HDMI to DP" adapter is a different product and does not work backwards. 1080p60 is far
  under what either kind carries.

**The target port map**, all four connectors on the 5080:

| Connector | What | Forced from cmdline |
|---|---|---|
| `HDMI-A-1` | dummy plug, stream output at 3456x2234 | no, the plug is a real sink |
| `DP-1` | parking output for hidden desktops | yes, 1024x768 |
| `DP-2` | the VIZIO through the active adapter | no, the TV's own EDID |
| `DP-3` | the LG | no |

**The naming trap.** The TV takes whichever `DP-*` name its physical port enumerates as,
and DP-1 is the parking output. If the TV claims DP-1 it inherits the parking config and
the desktops plugin starts hiding workspaces on a television. Plug it in, read
`niri msg outputs`, and if it claimed DP-1 either move it to the other port or swap which
connector `niri-desktops.nix` forces.

1. **Unplug the TV from HDMI-A-1 and seat the dummy plug there.** No reboot: the driver
   probes on hotplug.
2. **Put the TV on a free DP port through the active adapter**, then check which name it
   claimed. See the trap above.
3. **Confirm the plug's modes arrived.** `niri msg outputs` should show a make and model
   for HDMI-A-1 and a mode list beyond the no-EDID set (1024x768, 800x600, 640x480). An
   unchanged list means the plug is not presenting a sink.
4. **Set the mode if the plug's EDID lacks 3456x2234:**
   `niri msg output HDMI-A-1 custom-mode 3456x2234@60`, or `@120` if the mode list shows
   the plug trained FRL. With a live link the bandwidth check passes. Sinkless it never
   did.
5. **Rename the stream output in the config.** This is the whole migration, and every
   place `DP-2` appears as the stream output has to move together:
   - [`sunshine.nix`](../../modules/features/network/sunshine.nix) — drop
     `video=DP-2:3456x2234@60e` from `boot.kernelParams`, since a real plug needs no
     force, and correct the comment above it
   - `desktop/niri/config.kdl` — the `output "DP-2"` block becomes `output "HDMI-A-1"`,
     position and scale unchanged, plus a block for the TV on its new name if it wants one
   - `niri-desktops/plugin/Main.qml` — the `streamOutput` property
   - `niri-screencapture.nix` — the comment naming the parked outputs
   - `niri-colorpicker/eyedropper-builtin-loupe-picker.patch` — the capture filter
     skips the invisible outputs by exact name (`DP-1`, `DP-2`); the stream name
     becomes HDMI-A-1 and the TV's DP name must NOT be skipped. Missing DP-2 here is
     exactly how the picker regressed to capturing the stream output on 2026-08-19.
     A code-only patch edit leaves the cargo-vendor hash alone, but needs a rebuild.
   - `display-manager` — its roles map, `expectedModes`, parking coordinates and
     `stream-output` subcommand all name DP-2. That tool was still being written on
     2026-08-18, so let it settle before renaming inside it.
6. **Point Sunshine at it:** `output_name = HDMI-A-1`, and the same name in both halves of
   `global_prep_cmd`, then `systemctl --user restart sunshine`.
7. **On the Mac:** FPS 120 if the plug trained FRL, and raise the bitrate to match.

Expected after: `Selected monitor [... HDMI-A-1]` in the log, a 1728x1117-logical desktop
filling the panel, and the notch occluding the top-center strip of the bar.

## 4. Pair the client

1. In Moonlight on the Mac, add this host by its `100.x` Tailscale address. mDNS discovery
   is deliberately off (design doc §2), so it will not appear on its own.
2. Moonlight shows a PIN.
3. Enter that PIN on the web UI's **PIN** page, here.
4. The host's app list appears in Moonlight. Launch "Desktop".

## Troubleshooting

**Client cannot see the host at all.** Check `tailscale status` on both ends first. The
ports are closed to the LAN on purpose, so a client that is not on the tailnet sees nothing,
by design and not by fault.

**Host stops answering after working.** Check the service before suspecting the network:

```bash
systemctl --user is-active sunshine
```

Quitting the tray icon exits cleanly, and the unit is `Restart=on-failure`, so systemd
correctly does not bring it back. Start it again with `systemctl --user start sunshine`.

**Blank or tiny screen.** The display pick reverted or never saved. Redo §3.

**Stream is soft, blocky, or stutters.** Check the log says `Screencasting with Wayland's
protocol` and that an `nvenc` encoder was chosen. If it fell back to software encoding, that
is the CUDA build being lost, which means the package override in the module is not in
effect.

**One benign error to ignore.** `Failed to create client: Daemon not running` at startup is
Sunshine's avahi client finding no avahi daemon, because mDNS is deliberately disabled. It
has nothing to do with streaming.

## What not to use this for

Judging color. The stream is compressed 4:2:0 video regardless of it being 10-bit and full
range. The MacBook is the measured reference display for
`subsystems/color-management/`; a Moonlight window showing this machine's panel is not a
measurement of either one.
