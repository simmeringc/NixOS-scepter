# Remote desktop: Sunshine over the tailnet

Reaching this machine's desktop from the MacBook, with the full session rather than a
single forwarded window. Built 2026-08-17. Code is
[`modules/features/network/sunshine.nix`](../../modules/features/network/sunshine.nix);
the mechanical first-run procedure is [`pairing-runbook.md`](./pairing-runbook.md).

**Status: built and running, unproven end to end.** Capture initializes, all three NVENC
encoders probe clean, and the ports listen. No client has ever connected, because the host
is not on a tailnet yet (`tailscale status` says "Logged out"). Frames actually flowing is
the test that has not been run.

---

## 1. What was chosen and why

The requirement was the whole desktop, driven interactively, from macOS, without running
Linux on the Mac. Four candidates, three rejected.

**Sunshine + Moonlight (chosen).** A game-streaming host and client. The GPU encodes with
NVENC, Moonlight decodes in hardware on Apple silicon, and the protocol was designed for
the latency budget of a game rather than the latency budget of a remote shell. It carries
audio and full keyboard and mouse. Everything else on this list is a screenshot pump by
comparison. nixpkgs has a real NixOS module for it, so the wiring is small.

**wayvnc (rejected, but viable).** Verified compatible with this compositor before
choosing against it: niri advertises the full protocol set wayvnc requires
(`zwlr_screencopy_manager_v1` v3, `zwlr_virtual_pointer_manager_v1` v2,
`zwp_virtual_keyboard_manager_v1`, `zxdg_output_manager_v1` v3). It is the fallback if
Sunshine's capture path ever breaks, and it needs no elevated capability. Rejected only on
quality and latency. It has one property Sunshine lacks: `wayvnc -o Virtual-1` would stream
the vkms output as a genuinely separate headless screen rather than mirroring DP-3, and the
vkms output does offer real modes (up to 4096x2160). Worth revisiting if a second desktop
is ever wanted rather than a mirror.

**waypipe (rejected).** Forwards Wayland surfaces, so it needs a Wayland compositor on the
receiving end. macOS has none. Not viable, not a trade-off.

**X11 forwarding over XQuartz (rejected).** Works only for X11 clients, which means forcing
the Qt and GTK apps to `xcb`, and it never shows niri itself. It answers a different
question than the one asked.

## 2. Decisions in the module

Four settings that each look like they could be trimmed and cannot.

**`cudaSupport = true` on the package.** nixpkgs builds Sunshine with
`SUNSHINE_ENABLE_CUDA=false` unless the global `config.cudaSupport` is set, and it is not
set here (`base/nix.nix`). NVIDIA's VAAPI driver is decode-only, so the stock build leaves
this host with no hardware encoder at all and falls back to software x264, which cannot
keep up with a 4K screen. The override costs a local build: about 1 GiB of CUDA to fetch
plus a Sunshine compile, which is why the first rebuild after enabling is slow.

**`capSysAdmin` deliberately left off.** The upstream option exists for the DRM/KMS capture
path, and the initial expectation was that this host would need it, because niri does not
implement `zwlr_export_dmabuf_manager_v1`. That expectation was wrong. Sunshine's wayland
grabber captures through `zwlr_screencopy_manager_v1` plus `zwp_linux_dmabuf_v1`, both of
which niri does advertise, so it works unprivileged. Tested by building with the capability
removed and confirming the log still reads `Screencasting with Wayland's protocol`. A
network-listening service does not get `cap_sys_admin` it does not need.

**`openFirewall = false`.** Sunshine binds `0.0.0.0` on TCP 47984, 47989, 47990 and 48010,
so the firewall is the entirety of the protection. `network/tailscale.nix` already puts
`tailscale0` in `networking.firewall.trustedInterfaces`, which makes the stream reachable
from any tailnet peer and invisible to the LAN and the internet. Verified by evaluating the
built config: trusted interfaces are `tailscale0` and `lo`, and none of Sunshine's ports
appear in `allowedTCPPorts` or `allowedUDPPorts`. Turning this on would expose the web UI
and a handshake that is unauthenticated until a client pairs.

**`services.avahi.enable = false`.** The upstream module enables avahi with `mkDefault` so
Moonlight can find the host by mDNS on the local network. Enabling Sunshine therefore also
opened UDP 5353 to the LAN, started a responder daemon, and pulled in `cups-browsed`
alongside the already-running CUPS. Nothing else in this config wants avahi. Over a tailnet
the host is added by its `100.x` address anyway, so the discovery is worth little and the
three side effects are worth avoiding on a machine carrying this security posture. The cost
is one benign log line at startup: `Failed to create client: Daemon not running` is
Sunshine's avahi client finding no daemon, not a fault in the stream.

**Settings left app-managed.** `services.sunshine.settings` and `.applications` are both
unset on purpose. Setting either one renders a read-only config file and disables
configuration from the web UI, which is where the encoder, the bitrate and the display pick
actually live. That is app-managed state under README §6.3, so it stays in
`~/.config/sunshine`. The consequence is that the display pick is a manual first-run step
rather than a declared one. See the landmine below.

## 3. Evidence from this machine

Sunshine 2026.516.143833, niri 26.04, NVIDIA 595.84 open kernel module on an RTX 5080.

Encoders found at startup, all hardware:

```
Found H.264 encoder: h264_nvenc [nvenc]
Found HEVC encoder: hevc_nvenc [nvenc]
Found AV1 encoder: av1_nvenc [nvenc]
```

Capture path and stream format:

```
Screencasting with Wayland's protocol
Color coding: SDR (Rec. 709)   Color depth: 10-bit   Color range: JPEG
```

Ten-bit and full range is better than expected for a re-encoded stream, but this is still
compressed 4:2:0 video. **Do not judge color through it.** The MacBook is the measured
reference display for `subsystems/color-management/`, and a Moonlight window is not.

Render nodes: `renderD128` is the AMD iGPU, `renderD129` is the RTX 5080. Not trivia. Which
one capture allocates on is the second required first-run setting, and the answer is the
counter-intuitive one. See §4.

The node *numbers* are assignment-order dependent and can swap between boots, which is why
`config.kdl` pins niri's render device by PCI path. `adapter_name` is a path handed straight
to `open()`, so it takes the same by-path symlink and is pinned the same way:
`/dev/dri/by-path/pci-0000:10:00.0-render`. Use that form, not `renderD128`. Both pins then
name the same card by the same stable identifier, and a renumbering moves them together.

## 4. Landmines

**The default display pick is wrong on this host.** Sunshine captures whichever `wl_output`
enumerates first, and here that is `Virtual-1`, the 1024x768 vkms output the niri desktops
plugin parks windows on. DP-3, the actual LG panel, enumerates second. Left alone, a client
connects and gets a blank 1024x768 rectangle. This is the single likeliest reason the
stream appears broken. The fix is a first-run step in the runbook.

**The capture GPU must be the iGPU, which is the opposite of the obvious answer.** This one
took two wrong attempts to land, so the reasoning is worth stating in full.

Capture allocates a dmabuf and hands it to the compositor to render into. niri renders on
the **AMD iGPU**, not the NVIDIA card: `desktop/niri/config.kdl` pins `render-drm-device`
to PCI `10:00.0` because NVIDIA's EGL shares no buffer format with vkms's linear-only
planes, so without the pin the Virtual-1 parking output fails to connect and the desktops
plugin degrades. DP-3 still scans out on the NVIDIA card. A buffer allocated on the RTX 5080
therefore cannot be imported into the compositor's AMD EGL context, and niri answers the
screencopy request with `failed`:

```
WARN niri::handlers: error rendering for screencopy: error rendering to screencopy dmabuf
  1: Failed to convert between dmabuf and EGLImage
```

So `adapter_name = /dev/dri/renderD128`. NVENC stays available for encoding; only the
capture allocation moves. Capture on the iGPU, encode on the RTX 5080.

That alone is not sufficient, because `hardware/nvidia.nix` exports `GBM_BACKEND=nvidia-drm`,
`__GLX_VENDOR_LIBRARY_NAME` and `LIBVA_DRIVER_NAME` session-wide, and the NVIDIA GBM backend
refuses an AMD fd with `Failed to create GBM device`. The module unsets all three for the
Sunshine service only, via `serviceConfig.UnsetEnvironment`, leaving the session untouched.

Both halves are required. With only the env fix, auto-detection still picks wrong: Sunshine
walks `/dev/dri/card*` taking the first card with a connected connector
(`misc.cpp`, `find_render_node_with_display`), `readdir` order here is `card0, card2, card1`,
and `card0` is vkms whose `Virtual-1` connector always reports connected.

**The symptom of every one of these is identical and misleading**: the client connects,
audio plays, input works, and the screen is black. Audio and input never touch the capture
path, so their working tells you nothing. Read the logs on both sides, not one.

**Virtual-1 has now caused four distinct bugs on this machine**: the voxtype OSD picked it as
its monitor, Sunshine picked it as its capture output, Sunshine's GPU auto-detection picked
its card, and its linear-only planes are the reason niri renders on the iGPU at all, which is
what made the capture GPU counter-intuitive. Anything that enumerates outputs, cards or
connectors and takes the first one lands on it, because it is enumerated early and always
reports connected. Standing property of this host, not four coincidences.

**The field that fixes it is mislabelled.** The web UI calls it "Display Id" and its help
text asks for a numeric index, which is stale X11-era boilerplate. The wayland grabber
matches the `xdg_output` name first and only falls back to an index
(`wlgrab.cpp:73-91`), so the value is the string `DP-3`. A name is the better choice
regardless, because it survives hotplug reordering where an index does not.

**Quitting the tray icon stops the service silently.** The unit is `Restart=on-failure`, and
a tray quit exits 0, so systemd correctly does not restart it. This already happened once
during the build. If the host stops answering, check `systemctl --user is-active sunshine`
before assuming a network problem.

## 5. Open items

- Nothing has been paired. The end-to-end test is unrun.
- The host must be awake and logged in: Sunshine is a user service wanted by
  `graphical-session.target`, so this wakes nothing and starts no session.
- Node key expiry is the failure mode nobody sees coming. Tailscale expires node keys after
  180 days by default; if that fires while travelling, remote access dies and the fix
  requires physical access. Disable expiry for this node in the admin console.
- Whether a separate headless screen beats mirroring DP-3 is undecided. See the wayvnc note
  in §1 for the shape that would take.
