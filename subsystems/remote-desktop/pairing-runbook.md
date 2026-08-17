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
rectangle: the default pick is `Virtual-1`, the 1024x768 vkms parking output, because it
enumerates before the real panel.

## 3a. Pick the GPU — also required, and it is not the GPU you would guess

**Configuration → Audio/Video → "Adapter Name" → set it to `/dev/dri/by-path/pci-0000:10:00.0-render`.**

That is the **AMD iGPU**, not the RTX 5080. This looks wrong and is not. Use the by-path
symlink rather than `renderD128`: node numbers are assignment-order dependent and swap
between boots, and this is the same identifier `config.kdl` uses to pin niri's renderer, so
the two move together.

Capture buffers have to be importable by the compositor, and niri renders on the iGPU:
`desktop/niri/config.kdl` pins `render-drm-device` to PCI `10:00.0` so that the vkms
parking output keeps working, because NVIDIA's EGL shares no buffer format with vkms's
linear-only planes. DP-3 still scans out on the NVIDIA card. So the compositor's EGL context
is an AMD one, and a dmabuf allocated on the NVIDIA card cannot be imported into it.

The NVENC encoders stay available regardless. Capture happens on the iGPU, encoding on the
RTX 5080.

Leaving the field empty is not "use the sensible GPU", it is "auto-detect", and the
auto-detection is also wrong here: Sunshine walks `/dev/dri/card*` and takes the first card
with a connected connector, `readdir` order is `card0, card2, card1`, and `card0` is vkms
whose `Virtual-1` connector always reports connected.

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
the iGPU.

**NVIDIA environment leaking into an AMD allocation.** Sunshine says:

```
Error: [wayland] Failed to create GBM device
Error: Failed to initialize GBM
```

`hardware/nvidia.nix` exports `GBM_BACKEND=nvidia-drm`, `__GLX_VENDOR_LIBRARY_NAME` and
`LIBVA_DRIVER_NAME` session-wide, which makes GBM refuse an AMD fd. The module unsets all
three for this service only via `UnsetEnvironment`, so this should not recur; if it does,
that line was lost.

Save, then restart so the new config is read:

```bash
systemctl --user restart sunshine
```

Confirm it took:

```bash
journalctl --user -u sunshine -n 50 | grep -E 'Screencasting|Selected monitor|encoder'
```

Expected: `Selected monitor [LG Electronics - LG HDR 4K - DP-3]`, three `nvenc` encoders, and
**no `GBM` lines at all**. If it still says `Virtual-1`, §3 did not save. If GBM errors are
present, §3a did not save.

Both settings live in `~/.config/sunshine/sunshine.conf` and should read:

```
output_name = DP-3
adapter_name = /dev/dri/by-path/pci-0000:10:00.0-render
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
- **FPS: 60. Codec: HEVC.** AV1 is unavailable: the iGPU has no AV1 encode entrypoint.

## 3c. Scale — why the desktop looks small, and the local trade-off

Streaming a 2560x1440-logical desktop onto a MacBook whose own desktop is about 1512x982
makes everything arrive at roughly 59% of native size. The fix is host-side scale, not a
client setting.

This is wired as a `global_prep_cmd` in `sunshine.conf`, so it applies when a session starts
and reverts when it ends:

```
DP-3      1.5 -> 2.5   (2560x1440 logical -> 1536x864, near parity with the Mac)
Virtual-1 1.5 -> 2.5   (must move in lockstep, see below)
```

**Virtual-1 is not optional.** xwayland-satellite publishes one global Xft/DPI derived from
the smallest scale across all outputs, so leaving the parking output at 1.5 while DP-3 goes
to 2.5 pins every X11 app in the session to the wrong size. `config.kdl:44-54` documents this
and ends "Re-check this if DP-3's scale ever changes."

**The trade-off: the stream mirrors DP-3, so this resizes the physical LG too, for the
duration of the session.** That is normally invisible, because streaming implies nobody is
sitting at the LG. It is only wrong if someone is using the monitor while a session runs, or
if you want the two to look right simultaneously. Having both at once needs a *separate*
output to stream rather than a mirror, which this host cannot do cheaply: vkms exposes
exactly one connector and the desktops plugin already owns it, and configfs multi-display
vkms is not available on this kernel build. See design doc §1 for the shape that would take.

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
