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

**Configuration → Audio/Video → "Display Id" → set it to the string `DP-3`.**

Not a number, despite what the field's help text says. The reasoning is in the design doc
§4; the short version is that the help text is stale X11 boilerplate and the wayland
grabber matches by output name first.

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

Expected: `Selected monitor [LG Electronics - LG HDR 4K - DP-3]`, three `nvenc` encoders,
and **no GBM errors**. If it says `DP-1` (or `Virtual-1` historically), §3 did not save.

Both settings live in `~/.config/sunshine/sunshine.conf` and should read:

```
output_name = DP-3
adapter_name = /dev/dri/by-path/pci-0000:01:00.0-render
encoder = nvenc
```

They are app-managed rather than declared in Nix, so a config reset loses them and the host
goes back to a black screen. If that happens twice, declare them via
`services.sunshine.settings` and accept losing web UI configuration (design doc §2).

## 3b. Client-side settings, and the one that is counter-intuitive

In Moonlight on the Mac:

- **Resolution: 3840x2160.** Do not ask for less. Sunshine captures the physical framebuffer
  with DP-3's scale already baked in, so a smaller request does not enlarge anything, it
  downscales the capture and smears text. 2560x1440 was tried and was materially harder to
  read than 4K.
- **Bitrate: 80-100 Mbps.** The default negotiated 7.3 Mbps, which is what "the resolution is
  bad" actually looks like. Sunshine's own `Maximum Bitrate` is 0, so the client is the only
  limiter.
- **FPS: 60. Codec: HEVC.** AV1 became available when encoding moved to the 5080's NVENC
  (2026-08-18); the iGPU's VCN had no AV1 encode entrypoint. HEVC remains the tested
  default.

## 3c. Scale — why the desktop looks small, and the local trade-off

Streaming a 2560x1440-logical desktop onto a MacBook whose own desktop is about 1512x982
makes everything arrive at roughly 59% of native size. The fix is host-side scale, not a
client setting.

This is wired as a `global_prep_cmd` in `sunshine.conf`, so it applies when a session starts
and reverts when it ends:

```
DP-3  1.5 -> 2.0   (2560x1440 logical -> 1920x1080, near parity with the Mac)
DP-1  1.5 -> 2.0   (the parking output; must move in lockstep, see below)
```

**The parking output is not optional** (DP-1 since 2026-08-18, Virtual-1 before).
xwayland-satellite publishes one global Xft/DPI derived from the smallest scale across all
outputs, so leaving the parking output at 1.5 while DP-3 goes to 2.5 pins every X11 app in
the session to the wrong size. config.kdl's parking-output comment documents this and ends
"Re-check this if DP-3's scale ever changes."

**The trade-off: the stream mirrors DP-3, so this resizes the physical LG too, for the
duration of the session.** That is normally invisible, because streaming implies nobody is
sitting at the LG. It is only wrong if someone is using the monitor while a session runs, or
if you want the two to look right simultaneously. Having both at once needs a *separate*
output to stream rather than a mirror. Since 2026-08-18 that is no longer expensive in
principle: the parking output is a cmdline-forced connector on the 5080, and the card has
two more unused connectors (DP-2, HDMI-A-2) that could be forced the same way and streamed
instead of mirroring DP-3. Unbuilt; see design doc §1 for the original analysis.

To change the number, edit the `global_prep_cmd` line in `~/.config/sunshine/sunshine.conf`.
`niri msg output` changes are temporary and never written to niri's config, so a bad value
cannot outlive a restart.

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
