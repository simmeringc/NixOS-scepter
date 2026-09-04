# Remote desktop: Sunshine over the tailnet

Reaching this machine's desktop from the MacBook, with the full session rather than a
single forwarded window. Built 2026-08-17. Code is
[`modules/features/network/sunshine.nix`](../../modules/features/network/sunshine.nix);
the mechanical first-run procedure is [`2026-08-17_pairing-runbook.md`](./2026-08-17_pairing-runbook.md).

**Status: live at 120 Hz since 2026-08-21** — the dedicated Mac-shaped output runs
3456x2234@120 on DP-2, the reflashed dummy plug behind an active DP-to-HDMI 2.1
adapter, from a DisplayID timing in the plug's EDID; the 5080's HDMI port carries the
TV. Sunshine captures it with NVENC; the 2026-08-20 Moonlight session verified point
parity end to end at 60, and a 120 fps client session verified the full chain the
night of the swap (`Requested frame rate [120fps]`, no capture or encode errors).
The dated amendments below supersede the paragraphs they follow, so read them before
acting on anything above them. The paragraph that follows describes the
pre-verification state this document was born in.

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

**`cudaSupport = true` on the package — and this turned out to be pointless here.** It was
added to get NVENC, on the reasoning that NVIDIA's VAAPI driver is decode-only so the stock
build would fall back to software x264. Both halves of that are true and the conclusion was
still wrong: **NVENC cannot be used on this machine at all.** See §2a. The override survives
only because removing it is a rebuild nobody has needed yet; it should go.
*(2026-08-18: it stays after all — see the §2a amendment. NVENC is now the encoder in use,
so the override is load-bearing.)*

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
actually live. That is app-managed state, so it stays in
`~/.config/sunshine`. The consequence is that the display pick is a manual first-run step
rather than a declared one. See the landmine below.

_Amended 2026-09-03: the first-run step is seeded now. `sunshine.nix` installs the verified
`sunshine.conf` (`output_name`, `adapter_name`, `encoder`, `global_prep_cmd`, `capture`) at
Home Manager activation when the file is absent or empty, and never overwrites it, so the
web UI and `device-manager stream-output` keep owning the file afterwards.
`services.sunshine.settings` stays unset: the seed is a plain file, not a rendered read-only
config. The reinstall's 0-byte conf, which Sunshine reads as "auto" (the parking output, no
adapter pin, the portal consent dialog), is what prompted it._

## 2a. The encoder has to be VAAPI on the iGPU, and that is forced

This is the constraint the whole configuration bends around, so it is worth stating on its
own.

Sunshine's pipeline is: allocate a dmabuf, have the compositor render into it, import it into
a GL context, colour-convert, hand it to the encoder. The buffer, the GL context and the
encoder all have to agree on a GPU.

- The buffer must be on the **iGPU**, because that is where niri renders (§4). Anything else
  and niri refuses the screencopy.
- NVENC needs CUDA/GL interop, which puts Sunshine's GL context on the **NVIDIA** card.

Those cannot both hold. With NVENC selected, every frame died at
`glEGLImageTargetTexture2DOES` with `GL_INVALID_OPERATION` (`graphics.cpp:620`): the
EGLImage was created and could not be bound as a texture, because image and context were on
different cards. The stream connected, carried audio, accepted input, and showed black.

So `encoder = vaapi`. Capture, GL and encode all land on the iGPU and the NVIDIA card is not
in the video path at all. The Ryzen 7 9800X3D's Raphael iGPU advertises
`VAProfileH264High`, `VAProfileHEVCMain` and `VAProfileHEVCMain10` with
`VAEntrypointEncSlice`, so HEVC including 10-bit is available. No AV1 encode: sunshine logs
`No usable encoding entrypoint found for profile VAProfileAV1Profile0` and moves on.

The trade is real and worth naming: a small iGPU encoder instead of a 5080's NVENC. The only
way to get NVENC back is to move niri's rendering to the NVIDIA card, which breaks the vkms
parking output that the desktops plugin depends on. Not worth it. If the iGPU encoder proves
too weak at 4K, software x264 on eight fast cores is the next thing to try, not NVENC.

**Amendment 2026-08-18: the constraint above is dated truth.** Rendering DID move to the
NVIDIA card, and the parking output moved with it — vkms was replaced by a cmdline-forced
unused connector (DP-1) on the 5080 itself, which dissolves the "breaks the parking output"
half of the trade (window-management/rendering/2026-08-17_nvidia-primary-render-plan.md). Capture, GL
and NVENC now all sit on the 5080: `adapter_name = pci-0000:01:00.0-render`,
`encoder = nvenc`, the `UnsetEnvironment` line is removed from sunshine.nix, and AV1 encode
is available for the first time. The VAAPI analysis above remains correct for the
configuration it described.

## 2b. Scale, not resolution, is what makes the remote desktop usable

Stream at the panel's full 3840x2160. Asking Moonlight for a smaller stream does not make
anything bigger, because Sunshine captures the **physical** framebuffer with the 1.5x scale
already baked into those pixels. A smaller request just downscales that capture and smears
the text, which is measurably worse to read.

Size comes from the host's scale factor instead. DP-3 at 1.5x is a 2560x1440 logical
desktop; a MacBook's own is roughly 1512x982, so Linux UI arrives at about 59% of native Mac
size. Scaling DP-3 to 2.5 makes it 1536x864 logical, which lands close to parity.

That is wired as a `global_prep_cmd` in Sunshine so it applies per session and reverts on
disconnect, rather than as a config change that would leave the physical monitor unusable.
**Virtual-1 must be scaled in lockstep**: xwayland-satellite publishes one global Xft/DPI
taken from the smallest scale across all outputs, so leaving the parking output behind pins
every X11 app in the session to the wrong size. `config.kdl:44-54` documents that and ends
"Re-check this if DP-3's scale ever changes". This is that.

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

**Amendment 2026-08-18: decided — separate output, and Sunshine got the property wayvnc
was kept around for.** The mirror was used first and its two costs both bit: the
per-session scale flip of the physical LG got stuck when a client disconnected without
quitting (the undo fires on app quit, not disconnect), and a 16:9 stream letterboxes on
the 16:10-ish MacBook panel. DP-2 is now a second cmdline-forced connector on the 5080
(`video=DP-2:3456x2234@60e`, sunshine.nix), shaped to the 16" Mac's full panel including
the notch rows (the notch only occludes the top-center strip; taken for the space),
scale 2.0 for exact point parity, parked outside pointer reach and snapped adjacent to
DP-3 per session by the one remaining prep command. `output_name = DP-2`. The LG is no
longer touched by streaming at all. The desktops plugin ignores the output (Main.qml
`streamOutput`), and the end-to-end test is owed after the next reboot, which the forced
connector rides.

**Same day, later: a forced connector alone cannot carry the mode — a dummy plug is
required.** Tested live before the reboot by runtime-forcing both free connectors via
sysfs and pushing modes with `niri msg output ... custom-mode`. nvidia-drm rejected every
mode above the no-EDID default 1024x768 with `DrmError(TestFailed(crtc))` — on DP-2 (crtc
100) even 1280x800, and on HDMI-A-2 (crtc 119) the same at 3456x2234. The driver validates
atomic commits against the sink: DP wants link training, HDMI above 340 MHz wants an SCDC
handshake, and a bare connector answers neither. DP-1's 1024x768 parking mode only works
because it *is* the no-EDID default, not because forced modes are honored — which means
the `video=DP-2` cmdline mode is expected to fall back to 1024x768 at boot too, through
the same validation. Software EDID injection (`drm.edid_firmware`) was considered and
rejected: it caps near 1440p for the same SCDC reason. The decision is a **4K DP dummy
plug seated in DP-2** (real EDID + link-training endpoints, the standard headless
game-streaming fix, ~$10). Everything built stands unchanged; if the plug's EDID lacks
3456x2234 exactly, a `custom-mode` will succeed once a live link makes the bandwidth
check pass. Until the plug is seated, streaming means flipping `output_name` back to the
DP-3 mirror.

**Amendment 2026-08-18, after the reboot: the fallback prediction confirmed, and the
end-to-end test ran — on the mirror.** The forced connector rode the reboot and came up
exactly as predicted: DP-2 connected but at the no-EDID default 1024x768, the
`video=DP-2:3456x2234@60e` cmdline mode rejected by the same sink validation seen live
the day before. `niri msg output DP-2 mode` requests for anything higher silently no-op —
the modes never enter the connector's list, so there is nothing for niri to set. The
first real client connect landed on that connector and delivered the predicted wonk: a
512x384-logical desktop stretched across the MacBook panel.

Interim flip, per the §5 plan: `output_name = DP-3`, `global_prep_cmd` emptied (the
prep only moves DP-2, which a mirror session never touches), DP-2 re-parked at
20000,22000. The retired scale dance was *not* revived — the mirror streams the LG as-is
and accepts the bars. With that, the first end-to-end session ran clean: pairing already
held from 2026-08-17, `[wlgrab] Selected monitor [LG Electronics - LG HDR 4K - DP-3]`,
hevc_nvenc at a client-set 83.8 Mbps, Opus audio, no capture errors. "Nothing has been
paired / the end-to-end test is unrun" above is closed. What remains open is only the
plug: seat it in DP-2, restore the two conf lines (runbook §3 keeps them verbatim),
restart Sunshine.

**Amendment 2026-08-18, plug spec: HBR3, not the cheap plug.** "4K dummy plug" is
under-specified, and the two tiers differ in exactly the thing that matters. DP 1.2
(HBR2) is 21.6 Gbps raw, which carries 3456x2234 at 60 Hz and nothing past it. DP 1.4
(HBR3) is 32.4 Gbps raw, about 25.9 usable after 8b/10b coding, against roughly 23 Gbps
for 3456x2234@120 at 8-bit. It fits with headroom, so the tier of a $10 part is what
decides whether this is a 60 fps desktop or a 120 fps one. Buy HBR3, rated 4K120.

140 Hz was asked about and is out on three independent grounds: the same timing needs
about 27 Gbps, over HBR3 without DSC; the 16" MacBook Pro panel is ProMotion, capped at
120; and Moonlight's fps ladder ends at 120. Any one of the three settles it, so the
120 Hz target is the ceiling worth building toward.

**What the plug buys, as arithmetic.** 3456x2234 at scale 2.0 is 1728x1117 logical, and
1728x1117 is exactly the point space macOS runs by default on a 16" panel. Capture is
3456x2234, the stream is 3456x2234, and Moonlight's full-panel native option maps it 1:1,
so every stage of the chain is an integer and the result is genuine parity: UI arrives at
the physical size it would have in macOS, not near it. The one client-side requirement is
that the Mac stay on its Default display mode; a "More Space" mode makes macOS render
3456 to 3840 and resample back to the panel, costing sharpness for no change in apparent
size, because a fullscreen stream covers the panel either way.

**The one residual the plug does not fix: XWayland.** xwayland-satellite is the XSettings
manager for the X11 display and publishes a single global Xft/DPI derived from the
smallest scale across all outputs (config.kdl:44-54). DP-2's 2.0 never wins that
comparison against DP-3's 1.5, which is what keeps X11 apps correct at the desk, and the
cost lands on the stream instead: an X11 client draws a 1.5x buffer that niri upscales by
2.0 on this output, so it arrives the right physical size with soft edges. Native Wayland
apps are unaffected and exact. The practical blast radius is one app, because Steam is the
only X11-only client in this configuration (niri-xwayland.nix). Fixing it properly would
mean per-output XSettings, which the protocol does not have; the per-launch lever is
Steam's `-forcedesktopscaling 2`, untested here, and it would oversize Steam at the desk
in exchange.

**Correction, same day: the HBR3 plug is not a thing you can buy.** The bandwidth analysis
above holds and the shopping conclusion drawn from it did not. DP dummy plugs are
manufactured up to 4K60 and stop there (market survey 2026-08-18), while every 4K120
emulator on sale is HDMI 2.1, and this host has no HDMI port to give one: HDMI-A-1 on the
5080 carries the VIZIO, and HDMI-A-2 belongs to the AMD iGPU, so an HDMI plug would hang
off the card niri does not render on and could not be captured (§4). The surviving 120 Hz
route is DP-2 into an active DP 1.4 to HDMI 2.1 adapter with a 4K120 HDMI plug behind it,
which is two parts, an EDID reflash in some reports, and zero Linux evidence.

So the part to buy is a plain DP plug rated 3840x2160@60. 3456x2234@60 is about 11.5 Gbps
against HBR2's 17.28 usable, so it clears with room, and the whole reason for the plug —
native resolution as a separate desktop — is delivered at 60 either way. The listing trap
is the "3840x2160@17Hz" plugs: that refresh number means the plug trains a low link rate,
and it would fail this mode the same way a bare connector does.

**Amendment 2026-08-18, evening: the stream output moves to HDMI-A-1 and the TV gives up
the port.** The correction above closed the DP route at 60 Hz, and 120 was worth one more
look because its whole running cost is the client's bitrate slider, which Moonlight puts
near 100 Mbps at 3456x2234@120. Every 4K120 emulator sold is HDMI 2.1, and reaching one
from a DP port means an active DP-to-HDMI-2.1 adapter with the plug behind it: two parts,
an EDID reflash in some reports, no Linux evidence. But the 5080 has an HDMI port of its
own. The VIZIO was on it, and the VIZIO is expendable.

So HDMI-A-1 becomes the stream output with a 4K120 HDMI dummy plug in it, and the TV moves
to a DP port behind an active DP-to-HDMI adapter. What makes this the right shape rather
than a gamble is the floor: if the plug only trains HDMI 2.0 TMDS at 18 Gbps, 3456x2234@60
still fits at about 11.5 Gbps, so the failure case is exactly the 60 Hz the DP plug would
have delivered, for the same money and one fewer part in the chain.

Two things were rejected on the way. The AMD iGPU's HDMI-A-2 is physically free and costs
nothing to try, but it puts a scanout on the card niri does not render on, and §4 is a
record of this machine failing NVIDIA-to-AMD buffer imports. It stays as the thing to test
if the adapter disappoints, not as the plan. A passive DP-to-HDMI adapter was rejected
because DP++ dual-mode is undocumented on the 50-series, and an active one removes the
question for $19.

DP-2 stops being forced on plug day and becomes the TV's connector, DP-1 stays the parking
output, and the trap is that the TV claims whichever DP name its physical port enumerates
as. If that is DP-1, the desktops plugin would begin parking hidden workspaces on a
television. Runbook §3d carries the check and the full rename list, which now spans
sunshine.nix, config.kdl, the desktops plugin, a screencapture comment, the colorpicker
patch's invisible-output skip (added 2026-08-19 after the picker regressed to capturing
the stream output), and the display-manager tool another session was still writing that
day.

**Amendment 2026-08-20, plug day: executed, working, and two premises above died on
contact with the hardware.**

Both parts arrived and everything connected on the first try — the TV on DP-2 through
the active adapter (real modes, mangled identity strings), the plug on the 5080's HDMI
port, no DP-1 trap. Then the assumptions fell.

**First: the 5080's HDMI port is `HDMI-A-2` this boot, not HDMI-A-1.** The iGPU's
motherboard HDMI took HDMI-A-1. Cross-card HDMI numbering follows driver registration
order, which is not boot-stable — the same class of instability §3 records for render
node numbers, now observed for connector names. Every "HDMI-A-1" in the amendments above
is that stale assumption; the configs and runbook say HDMI-A-2 and carry the warning.

**Second: "with a live link the bandwidth check passes" was wrong, twice.** With the plug
seated and running 3840x2160@60 at 594 MHz, `TestFailed(crtc)` still met 3456x2234 at
both 120 and 60 — and then met a deliberately tiny 1280x800 custom modeline at 71 MHz,
which settled it: **nvidia-drm rejects every mode absent from the sink's EDID,
bandwidth notwithstanding.** Custom modelines, `custom-mode`, and cmdline `video=` modes
are all the same dead end (this also retroactively explains the DP-2 cmdline fallback,
which was never only about sinklessness). An EDID-listed 2560x1440@119.998 switched
fine. The Windows-world fix — NVIDIA Control Panel / CRU overrides — has no KMS
equivalent, and `debugfs=off` in the hardening config closed the kernel's per-connector
override without a reboot. So the mode went into the plug itself: its EDID EEPROM was
reflashed over DDC i2c with DTD1 swapped from 3840x2160@60 to 3456x2234@60 CVT-RB.
Tooling and both images (factory backup is the recovery path) live beside the runbook as
`2026-08-20_flash-plug-edid.py` and the two `.bin` files. A software reprobe updated the
kernel's EDID copy but not NVIDIA's mode list; a physical reseat did. The mode then
committed cleanly and Sunshine selects `HDMI-A-2` with NVENC.

**Third, the bandwidth arithmetic that picked this plug ignored blanking.** "3456x2234@60
is about 11.5 Gbps" counted pixels only; a standard CVT timing needs a 664 MHz clock,
over the 600 MHz TMDS ceiling. Reduced blanking (498.5 MHz) is what actually fits. And
the plug's "4K120" is VIC 118 at 4:2:0: its HF-VSDB advertises `Max_FRL_Rate = 0`, so
120 Hz at 3456x2234 (about 1000 MHz, needing a DisplayID extension block since classic
DTDs cap at 655.35 MHz) can never traverse this plug directly. 60 Hz parity is the
built, verified state — same day, a Moonlight session from the MacBook confirmed it end
to end: native-looking, exact point size, no bars.

**Amendment 2026-08-20, later: the 120 Hz experiment is scheduled.** A Cable Matters
102101 (8K-class active DP 1.4 to HDMI 2.1: HBR3 + DSC passthrough, RTX 5080 confirmed
by reviews) is ordered. The chain to test: reflashed plug behind the adapter on a DP
port, with a second EDID reflash first — the mode goes in a DisplayID extension, and
since the plug's EEPROM is exactly 256 bytes, that block REPLACES the CTA extension
(acceptable: behind a DP connection the HF-VSDB's TMDS/SCDC declarations and HDMI audio
caps stop mattering; keep the 3456x2234@60 DTD in the base block as the fallback).

Three untested gates, any one of which ends the experiment at the current 60:

1. The adapter must forward the reflashed EDID unmodified — Cable Matters firmware is
   known to rewrite sink EDIDs (their VRR-stripping update did exactly that).
2. nvidia-drm must not clamp against the branch device's reported downstream TMDS
   ceiling, which a TMDS-only sink may pin at 600 MHz. The Reddit-documented successes
   with this exact trick (including 3456x2234@120) were all Windows, where the NVIDIA
   control panel bypasses validation; there is no Linux equivalent and zero Linux
   evidence.
3. The adapter's HDMI side must tolerate carrying a mode its sink cannot train — for a
   dummy sink nobody needs real pixels, but the adapter may refuse or drop HPD.

The wiring cost is a full repeat of plug day's rename: all four 5080 connectors are
occupied, so the TV moves to the HDMI port natively (freeing its DP adapter and DP-2),
the plug+adapter chain takes DP-2, and every name in sunshine.conf, config.kdl, the
desktops plugin and the colorpicker patch moves again — plus a revert if a gate fails.
The adapter goes back inside its 30-day window in that case. Expectation-setting: the
only gain is motion smoothness on the stream; sharpness and latency class are unchanged,
so failure leaves nothing missing for desktop work.

**Amendment 2026-08-21, dongle-swap day: executed, and the experiment won —
3456x2234@120 scans out through the adapter.** The runbook's §3e is the mechanical
record; what belongs here is how each gate resolved, because two of the three resolved
differently than predicted.

Gate 2 (driver clamps against the branch's downstream TMDS ceiling) turned out not to
exist: before any reflash, the plug's own EDID-listed 3840x2160@119.88 committed on
DP-2 at 1186.81 MHz — 587 MHz past the sink's declared 600 MHz TMDS limit. Behind
this adapter nvidia-drm validates against the DP link, and HBR3 carries the 1003.52
MHz target with room. The Windows-only evidence generalized to KMS after all.

Gate 1 (adapter forwards EDID unmodified) split in half. With the CTA image the
passthrough was byte-exact. With the DisplayID image the adapter rewrote the base
block — no HDMI VSDB means it treats the sink as DVI-class and strips every DTD over
165 MHz, synthesizing a 1920x1080@60 preferred — while passing the DisplayID
extension it does not parse untouched. The mode that mattered survived precisely
because the adapter is ignorant of where it lives. Consequence: the @60 Mac-shaped
fallback DTD is dead through this adapter, and config.kdl pins the 120 mode by name
against a 1080p preferred.

Gate 3 (adapter refuses to carry a mode its sink cannot train) never fired — for a
dummy sink nobody needs real pixels, and HPD stayed stable across commits, replugs
and a Sunshine restart.

One new constraint surfaced: the adapter NAKs DDC writes (EIO at the first byte), so
any future reflash means seating the plug directly in an HDMI port — the flasher now
says so when it hits the bridge. And the plug's EEPROM being 256 bytes stays the
binding budget: the DisplayID extension replaced CTA entirely, which is what invited
the base-block rewrite above.

Verdict on the purchase: worth it. The chain delivers the full target — 1728x1117
logical at 120 Hz, integer-exact against the MacBook panel — for the cost of one
adapter, one extra reflash, and a rename that the EDID-identity output blocks in
config.kdl absorbed without edits. The remaining test is subjective: a Moonlight
session at 120 fps / ~100 Mbps from the couch.

## 6. Audio: the stream is a lane (2026-08-22)

How Sunshine's Linux audio actually works, read from its source (v2026.516,
`src/audio.cpp` + `src/platform/linux/audio.cpp`), because the observed behavior on
this machine did not match any of the folklore:

- **Per session** it creates three null sinks over the pulse API —
  `sink-sunshine-stereo`, `-surround51`, `-surround71`, one per channel layout it can
  offer — and unloads them when the last session's audio context dies. Between
  sessions they do not exist.
- At session start it **flips the default sink** to the null sink matching the
  client's negotiated layout (stereo, for the Mac) and remembers what was default; at
  the end of the last session it flips back. Only the first concurrent session flips.
- Its capture stream records that null sink's **monitor by name**, so the pin is a
  node property (`target.object = sink-sunshine-stereo`), not "follow the default".

Consequence: **the stream is an output lane like any other.** Connect and sound
follows to the Mac (the flip); select the TV in any audio UI and the Mac goes silent
(apps follow the default away, the capture stays pinned to a now-silent sink); select
the stream sink and the room goes silent. Isolation needs no configuration — it is the
stock mechanic, working.

**The incident that looked like "everything always plays to the Mac":** the live
capture stream carried metadata `target.node = -1`, which overrides the name pin and
means "follow the default sink" — from then on every lane selection dragged the
capture along with it. The writer, pinned down in pipewire-pulse 1.6.8 source
(`pulse-server.c`, `do_move_stream`) after a fresh session reproduced it: any
PulseAudio-protocol move against the record stream, i.e. pavucontrol's Recording
dropdown. The trap is that PulseAudio defines *moving a stream to the device that is
currently default* as "unset the preference" and writes exactly this `-1` — so
re-selecting the entry the stream is already on, the natural thing to click while
debugging silent audio, is what poisons the pin. It looked spontaneous because the
capture initially lands linked where the override also points.

Two answers, both live: `sunshine.nix` now injects `node.dont-reconnect` into the
stream via a `pulse.rules` fragment — pipewire-pulse refuses the move outright before
any metadata is written (same file, the guard precedes the write) — plus
`state.restore-*` opt-outs so WirePlumber can never remember one. And the Device
Manager owns the state regardless: the `lanes` collector reports the pin
(`isolated`), the Sound page grades a moved capture warn, and
`device-manager stream-repin` deletes stray metadata so WirePlumber re-links the
capture to its own sink. A reconnect fixes it too, since the metadata dies with the
stream node. The rule loads when pipewire-pulse (re)starts, so it arms at the next
login or a manual `systemctl --user restart pipewire-pulse` between sessions.

**Amendment 2026-08-26: the first of those two answers was never armed, and the
second one caused the damage it was repairing.** The `pulse.rules` fragment matched
`media.name = "sunshine-record"`, and `pulse.rules` are evaluated against a pulse
CLIENT's properties at connect time, before any of its streams exist — every example
in the stock `pipewire-pulse.conf` matches `client.name`, `application.name` or
`application.process.binary`, and none matches a per-stream key. So it matched
nothing. Confirmed on a live session: the fragment was loaded and merged (visible in
`pw-config -n pipewire-pulse.conf list` as `override.2.0.pulse.rules`) while none of
`node.dont-reconnect`, `state.restore-props` or `state.restore-target` appeared on
the capture stream. Now matched on `application.name = "sunshine"`.

Worse, with the guard inert, `stream-repin` could not hold. Clearing the override
makes WirePlumber re-link the capture to `sink-sunshine-stereo`; that re-link is a
move to whatever is *currently* the default sink, which during a session is that same
sink; and PulseAudio spells "move to the current default" as "unset preference".
Measured twice on 2026-08-26: metadata cleared at 02:45:32, `target.node = -1` back
at 02:45:34, then stable for 90 seconds with nobody touching a mixer. The repair
triggered the damage. So the ordering matters even by hand — move the default off the
stream sink first, then repin — and the sequence in section 6 that reads "select the
TV in any audio UI and the Mac goes silent" only holds once the guard actually arms.

Constraints that must survive future cleanups:

- **Never block or unload the two surround sinks at the PipeWire level.** Sunshine
  engages the default-flip mechanic only when all THREE null sinks created cleanly
  (`nullcount == 3` in `audio.cpp`); kill one and the capture silently degrades to
  following the default — the exact leak. They are hidden in the app's Sound page
  instead (marked `stream-unused` by the lanes collector).
- **`audio_sink` / `virtual_sink` stay unset in sunshine.conf.** With host audio off
  (the default), the null-sink path is preferred regardless, so setting them buys
  nothing here and `audio_sink` only matters for Moonlight's "Play audio on host PC"
  mode — which disables the flip, captures the default, and un-isolates everything.
  Leave that client checkbox off; the deliberate both-lanes case is Device Manager's
  `duo` (a transient pw-loopback mirroring the default sink onto one chosen lane).
