# Pairing runbook

The mechanical procedure for getting a Moonlight client onto this host. Undated on purpose:
it is meant to stay true and get edited, unlike the design record beside it. What was built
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

**Configuration → Audio/Video → "Display Id" → set it to the string `DP-2`** (or `DP-3`
while the dummy plug is not seated — the live interim, below).

Not a number, despite what the field's help text says. The reasoning is in the design doc
§4; the short version is that the help text is stale X11 boilerplate and the wayland
grabber matches by output name first.

`DP-2` is the dedicated stream output (since 2026-08-18): a second forced connector on
the 5080, shaped 3456x2234 — the 16" MacBook Pro's full panel, notch rows included, so a
session is 1:1 pixels with no letterboxing and never touches the LG. The physical notch
occludes the streamed desktop's top-center strip (Noctalia's center bar widgets);
accepted for the extra space.

DP-2 is a separate desktop, not a mirror: pull work over with
`niri msg action move-workspace-to-monitor-right`, or slide the pointer across DP-3's
right edge during a session.

**DP-2 must have a DP dummy plug seated in the physical port — one that genuinely does
4K60, which is the top of the market (§3d).** The forced connector
alone comes up at 1024x768: nvidia-drm refuses any mode above the no-EDID default on a
sinkless connector (DP has no link training to run, HDMI above 340 MHz has no SCDC sink
to handshake — both verified refused live, design doc; the 2026-08-18 reboot confirmed
the cmdline mode falls back the same way). The plug provides the EDID and link endpoints
and the mode question evaporates; the seating procedure is §3d. If DP-2 reads 1024x768
in `niri msg outputs`, the plug is
missing or unseated; a session on it is a 512x384-logical desktop smeared across the Mac
panel (seen live 2026-08-18, first client connect).

**Until the plug is seated, use the DP-3 mirror: `output_name = DP-3`, and empty the
prep command** (`global_prep_cmd = []` — it only moves DP-2, which a mirror session
never touches). This is the live configuration as of 2026-08-18 and it is verified end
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

Expected: `Selected monitor [Unknown - Unknown - DP-2]` (the forced connector has no
EDID, so no make or model), three `nvenc` encoders, and **no GBM errors**. If it says
`DP-1` (or `Virtual-1` historically), §3 did not save.

Both settings live in `~/.config/sunshine/sunshine.conf`. With the dummy plug seated
(the target state) it reads:

```
output_name = DP-2
adapter_name = /dev/dri/by-path/pci-0000:01:00.0-render
encoder = nvenc
global_prep_cmd = [{"do":"/run/current-system/sw/bin/niri msg output DP-2 position set 2560 0","undo":"/run/current-system/sw/bin/niri msg output DP-2 position set 20000 22000"}]
capture = wlr
```

Without the plug (live since 2026-08-18), the mirror interim differs in exactly two
lines: `output_name = DP-3` and `global_prep_cmd = []`. Plug day is those two lines back
plus `systemctl --user restart sunshine`.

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
  is exactly DP-2's mode, so neither side scales anything: capture, encode, and display
  are all 1:1. The general rule
  stands if the shapes ever diverge again — never request less than the capture
  resolution, because Sunshine downscales before encoding and smears text (2560x1440
  against a 4K capture was materially harder to read).
- **Bitrate: 80-100 Mbps.** The default negotiated 7.3 Mbps, which is what "the resolution is
  bad" actually looks like. Sunshine's own `Maximum Bitrate` is 0, so the client is the only
  limiter.
- **FPS: 60. Codec: HEVC.** AV1 became available when encoding moved to the 5080's NVENC
  (2026-08-18); the iGPU's VCN had no AV1 encode entrypoint. HEVC remains the tested
  default. 60 stays the number after plug day: a DP dummy plug tops out there (§3d).
- **macOS display setting: Default (1728x1117), not a "More Space" mode.** This is the
  Mac side, not Moonlight's. Default is a true 2x of the panel, so the stream lands 1:1;
  a More Space mode makes macOS render 3456 -> 3840 and resample back down to the panel,
  which costs sharpness and buys nothing (the window fills the panel either way, so the
  UI is the same physical size in both).

## 3c. Scale and position — all static now, except one prep command

Scale needs no per-session dance anymore. DP-2 is permanently scale 2.0 in config.kdl,
which makes it 1728x1117 logical — exactly the 16" Mac's native point resolution, so UI
arrives at native Mac size with nothing resized anywhere. DP-3 stays at 1.5 and the LG is
never touched by a session. xwayland-satellite's global Xft/DPI follows the smallest scale
across outputs, which remains DP-3's 1.5 (DP-2's 2.0 never wins that comparison), so X11
apps are unaffected.

What remains session-scoped is *position*. Moonlight sends relative pointer motion, so the
cursor can only enter DP-2 by sliding across a shared edge — but an always-adjacent
invisible output would eat the cursor at the desk. The one `global_prep_cmd` in
`sunshine.conf` snaps DP-2 adjacent to DP-3 (2560,0) when a session starts and re-parks it
(20000,22000) on quit. Same caveat as ever: the undo fires on **app quit**, not on
disconnect — a session left merely disconnected keeps DP-2 adjacent, which is invisible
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

Retiring the mirror interim. Everything is already built, and nothing needs a rebuild unless
the mode moves to 120 Hz.

**Buy a DP plug rated 3840x2160@60, and read the refresh number in the listing.** Plenty
of "4K" DP plugs are 3840x2160@17Hz. That number is the tell: the plug trains only a low
link rate, and 3456x2234@60 needs about 11.5 Gbps, more than RBR or HBR1 carries. A plug
that genuinely does 4K60 trains HBR2 or better and clears it with room.

**60 Hz is the ceiling of this route.** DP dummy plugs are not manufactured above 4K60
(market survey 2026-08-18) and the 4K120 emulators on sale are all HDMI 2.1, which this
box has no port to give: HDMI-A-1 on the 5080 is the VIZIO's, and the only other HDMI
connector is HDMI-A-2 on the AMD iGPU, the wrong card for capture entirely (§3a). A 120 Hz
chain therefore means DP-2 into an active DP 1.4 to HDMI 2.1 adapter with a 4K120 HDMI plug
behind it. Reported working on Windows, sometimes after reflashing the plug's EDID from a
real display, with no Linux evidence either way. Not the first thing to buy, and 140 Hz is
not reachable at all. Numbers in the design doc §5.

1. **Seat the plug in the DP-2 port.** No reboot: the connector is already forced, so the
   driver re-probes on hotplug.
2. **Confirm the modes arrived.** `niri msg outputs` should now show a make and model for
   DP-2 and a mode list beyond the no-EDID set (1024x768, 800x600, 640x480). An unchanged
   list means the plug is unseated or is not presenting a sink.
3. **Set the mode if the plug's EDID lacks 3456x2234:**
   `niri msg output DP-2 custom-mode 3456x2234@60`. With a live link the bandwidth check
   passes; sinkless it never did.
4. **Make it permanent.** The mode already rides the kernel cmdline in
   [`sunshine.nix`](../../modules/features/network/sunshine.nix)
   (`video=DP-2:3456x2234@60e`), so a plug that trains the link is the only missing half.
   A different refresh goes there, or in a `mode "..."` line in the DP-2 block of
   `config.kdl`.
5. **Restore the two conf lines** in `~/.config/sunshine/sunshine.conf` — `output_name`
   back to `DP-2` and the `global_prep_cmd` from §3 — then
   `systemctl --user restart sunshine`.
6. **On the Mac:** leave FPS at 60 and the bitrate at 80-100 Mbps, both already tuned
   for exactly this mode.

Expected after: `Selected monitor [... DP-2]` in the log, a 1728x1117-logical desktop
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
