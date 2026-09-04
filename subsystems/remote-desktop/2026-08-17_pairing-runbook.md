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

_Amended 2026-09-03:_ the tailnet is locked, so a node with a fresh key (every root
reinstall) also has to be signed from the Mac before it can see peers, and the new node gets
a new `100.x` address, so add the host to Moonlight by its MagicDNS name `nixos` rather than
the address. The lock, the signing commands and the expiry checkbox for the current node
are in `subsystems/network/2026-09-03_tailnet-and-tailcat.md`.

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

> **Since 2026-09-03 the rebuild seeds this.** `network/sunshine.nix` writes the verified
> block from §3a into `~/.config/sunshine/sunshine.conf` when the file is absent or empty,
> which is the state a fresh home starts in (the reinstall came up streaming the parking
> output for exactly that reason). On a fresh home §3 and §3a are a check, not data entry:
> confirm `Selected monitor [... DP-2]` in the log and move on to §4. The web UI still owns
> the file afterwards.

**Configuration → Audio/Video → "Display Id" → set it to the string `DP-2`.**

Not a number, despite what the field's help text says. The reasoning is in the design doc
§4; the short version is that the help text is stale X11 boilerplate and the wayland
grabber matches by output name first.

`DP-2` is the dedicated stream output, shaped 3456x2234 — the 16" MacBook Pro's full
panel, notch rows included, so a session is 1:1 pixels with no letterboxing and never
touches the LG. The physical notch occludes the streamed desktop's top-center strip
(Noctalia's center bar widgets); accepted for the extra space. The output has moved
twice: built on DP-2 2026-08-18, moved to the 5080's HDMI port on plug day 2026-08-20
(HDMI plugs were the only 4K120 emulators), and back to DP-2 on 2026-08-21 behind an
active DP-to-HDMI 2.1 adapter for the 120 Hz chain (§3e). The 5080's HDMI port now
carries the VIZIO on a plain cable.

**Connector names here are not boot-stable.** On 2026-08-20 the 5080's HDMI port
enumerated as `HDMI-A-2` and the AMD iGPU's motherboard HDMI as `HDMI-A-1` — the reverse
of what the 2026-08-18 record assumed; HDMI numbering is assigned across cards in driver
registration order. config.kdl copes by matching the plug and the TV by EDID identity
rather than connector name, so their scale and parking survive a flip — but this field,
the prep commands, and the other name-based consumers (§3d step 5) do not. If the stream
ever comes up wrong after a reboot, check where each name lives (`niri msg outputs`,
`readlink /sys/class/drm/card*/device` against PCI `01:00.0`) before touching anything.

It is a separate desktop, not a mirror: pull work over with
`niri msg action move-workspace-to-monitor-left`, or slide the pointer across DP-3's
LEFT edge during a session — the MacBook physically sits left of the LG, and since
2026-08-20 the session snap matches the desk.

**DP-2 must have the dummy plug seated behind the adapter, and the plug's EDID is
load-bearing (§3d).** The mode question turned out to be harder than "a plug provides
link endpoints": nvidia-drm refuses EVERY mode absent from the sink's EDID — custom
modelines, `niri msg output custom-mode`, and cmdline `video=` modes all fail the atomic
test identically, even a 71 MHz toy mode on a healthy link (verified live 2026-08-20).
So the modes live in the plug's own EEPROM: 3456x2234@60 as the preferred DTD
(CVT reduced-blanking, 498.5 MHz — standard CVT needs 664 MHz, over the plug's 600 MHz
TMDS ceiling), and since 2026-08-21 also 3456x2234@120 in a DisplayID extension
(CVT-RB2, 1003.52 MHz; §3e). Tooling and all three EDID images:
`2026-08-20_flash-plug-edid.py` beside this file, factory backup committed. A
replacement plug must be reflashed the same way.
If the stream output reads 1024x768, 1920x1080 or 3840x2160 in `niri msg outputs`, the
plug is missing, unseated, or unflashed (1920x1080 is the adapter's synthesized
preferred, §3e); a session on it is wrong-sized on the Mac panel.

**The DP-3 mirror interim is closed** (was live 2026-08-18 → 2026-08-20). If it is ever
needed again: `output_name = DP-3` and `global_prep_cmd = []`, keep Moonlight at native
resolution and accept the bars.

Skipping this is the single likeliest reason a client connects and sees a blank grey
rectangle: the default pick is the desktops parking output, the invisible 1024x768
connector (`DP-1` since 2026-08-18, vkms `Virtual-1` before), because it can enumerate
before the real panel.

## 3a. Pick the GPU

**Configuration → Audio/Video → "Adapter Name" → set it to `/dev/dri/by-path/pci-0000:01:00.0-render`.**

That is the **RTX 5080**, the card niri renders on since 2026-08-18
(window-management/rendering/2026-08-17_nvidia-primary-render-plan.md). Use the by-path symlink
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

Expected: `Selected monitor [PNP(LLV) - WOIEYEK 4K120 - DP-2]` (seen live
2026-08-21), three `nvenc` encoders, and **no GBM errors**. If it says `DP-1` (or
`Virtual-1` historically), §3 did not save.

Both settings live in `~/.config/sunshine/sunshine.conf`. The live, verified state since
the dongle swap 2026-08-21, with the TV slide removed 2026-08-26:

```
output_name = DP-2
adapter_name = /dev/dri/by-path/pci-0000:01:00.0-render
encoder = nvenc
global_prep_cmd = [{"do":"/run/current-system/sw/bin/device-manager stream-gate DP-2"},{"do":"/run/current-system/sw/bin/niri msg output DP-2 position set -- -1728 161","undo":"/run/current-system/sw/bin/niri msg output DP-2 position set 20000 22000"}]
capture = wlr
```

`device-manager stream-output DP-2` writes the same two lines; the four copies of the
resting coordinates (config.kdl, this prep, device-manager.sh, and the seed in
`sunshine.nix`) must move together.

The `stream-gate` entry (added 2026-08-22) runs before either slide: on that day a
Moonlight connect landed while rebuild switches were blinking the connectors, sunshine
saw no DP-2 and fell back to the first Wayland monitor - DP-1, the parking output - and
streamed it until restarted. The gate waits up to 10 s for DP-2 at its real mode and
otherwise refuses the session, so the failure is a retryable connect error instead of a
silently wrong monitor.

`capture = wlr` pins the wlr-screencopy grabber. Without it Sunshine probes every capture
backend at each startup, and the xdg-desktop-portal probe pops a "Share Screen" consent
dialog on the desktop at every restart, login, and reboot; cancelling it is what the
`[portalgrab] ... response code: 2` startup error was. The portal path loses to
screencopy here anyway, so nothing is given up by pinning.

They are app-managed rather than declared in Nix. Since 2026-09-03 `sunshine.nix` seeds this
exact block at Home Manager activation when the file is absent or empty (the reinstall's
0-byte conf is what prompted it), so a wipe or an emptied file heals at the next switch. A
reset that leaves a non-empty conf without these keys still loses them and the host goes
back to a black screen. If that happens twice, declare them via `services.sunshine.settings`
and accept losing web UI configuration (design doc §2).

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
- **FPS: 120 since the dongle swap (§3e); the output scans out at 120 permanently.**
  Codec: HEVC. AV1 became available when encoding moved to the 5080's NVENC
  (2026-08-18); the iGPU's VCN had no AV1 encode entrypoint. HEVC remains the tested
  default. The bitrate goes up with the rate: Moonlight estimates about 100 Mbps at
  3456x2234@120, and the client-side slider is the only limiter. A 60 fps session
  against the 120 Hz output also works; nothing needs flipping for it.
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
invisible output would eat the cursor at the desk. The `global_prep_cmd` in
`sunshine.conf` arranges the room's physical order, MacBook / LG / TV left to right
(the `--` before a negative x is required or niri parses it as a flag). Session start:
the stream output takes the spot adjacent to DP-3's left edge at -1728,161. Quit: it
re-parks (20000,22000). One output moves, and only that one.

**Amendment 2026-08-26: the prep no longer moves the TV, because a two-output dance
cannot survive a hotplug.** The TV used to rest flush against DP-3's *left* edge
(-1280,360) and slide one slot further left to -3008,360 to clear the spot the stream
output wanted. That works only when the TV is already attached when a session starts.
Power it on mid-session and the `do` has long since run: niri applies the config.kdl
position against a stream output already sitting at -1728,161, finds a 1280x720 rect
overlapping a 1728x1117 one, logs `falling back to automatic placement` at WARN, and
puts the TV wherever it likes. Observed that evening at 22:16, having started the
session at 21:55. config.kdl now rests the TV on DP-3's RIGHT edge (2560,360), which is
where the room actually has it, and the two rects can no longer contend in either
order. Removing a moving part beat sequencing it.

The TV's numbers follow from its scale: 1.5 (it must never be the smallest scale across
outputs, or satellite pins every X11 app to 1x), which makes 1920x1080 into 1280x720
logical — so on DP-3's right edge it starts at x=2560 and ends at 3840, not the 4480 of
its native size. The y offsets are
vertical centering, and they are what makes crossing feel right: the Mac (1117 logical
rows) and the TV (720) are both shorter than the LG (1440), and top-aligned at y=0 the
pointer hit a wall anywhere in the LG's bottom half. Centered, the crossing band is the
whole middle of the screen; only the LG's extreme top and bottom strips stay walled,
which no alignment can avoid against a shorter neighbor. Same caveat as ever: the undo fires on **app quit**, not on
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

## 3d. Plug day — executed 2026-08-20

Two parts, one rename, and one discovery that reshaped the procedure: **the plug's EDID
had to be reflashed**, because nvidia-drm rejects every mode not present in the sink's
EDID (design doc, 2026-08-20 amendment). The stream output moved from DP-2 to the
5080's HDMI port, because every 4K120 dummy plug made is HDMI 2.1 while DP plugs stop at
4K60 (design doc §5). The VIZIO had that port, so the TV moved to a DP port on an active
adapter and gave it up.

**The parts.**

- **A 4K120 HDMI 2.1 dummy plug** (WOIEYEK, arrived 2026-08-20). The "4K120" branding is
  VIC 118 at 4:2:0 over TMDS: its HF-VSDB says `Max_FRL_Rate = 0`, so the real ceiling is
  600 MHz TMDS — 3456x2234 fits at 60 with reduced blanking (498.5 MHz) and can never fit
  at 120 (about 1000 MHz). The 60 Hz floor held; the 120 hope did not.
- **An active DP-to-HDMI adapter** for the TV (Plugable). Active, not passive: passive
  depends on the GPU exposing DP++ dual-mode, which NVIDIA does not document for the
  50-series. Uni-directional, DP source to HDMI sink. 1080p60 is far under what it
  carries. Its EDID passthrough mangles the TV's identity strings (shows as Unknown) but
  the modes arrive intact.

**The port map as it actually enumerated**, all four connectors on the 5080:

| Connector | What | Mode source |
|---|---|---|
| `HDMI-A-2` | dummy plug, stream output at 3456x2234 | the plug's reflashed EDID |
| `DP-1` | parking output for hidden workspaces | cmdline force, 1024x768 |
| `DP-2` | the VIZIO through the active adapter | the TV's own EDID |
| `DP-3` | the LG | its EDID |

**The 5080's HDMI is `HDMI-A-2`, not the HDMI-A-1 the 2026-08-18 record assumed** — the
iGPU's motherboard HDMI took HDMI-A-1 this boot. HDMI connector numbers are assigned
across cards in driver registration order, which can swap between boots. Verify with
`readlink /sys/class/drm/card*/device` against PCI `01:00.0` before acting on a name.

**The naming trap** (did not fire, stays a trap). The TV takes whichever `DP-*` name its
physical port enumerates as, and DP-1 is the parking output. If the TV claims DP-1 it
inherits the parking config and the desktops plugin starts hiding workspaces on a
television. It claimed DP-2 — which then held the old stream-output block, so the TV came
up parked off-screen at scale 2 until the config.kdl rename landed. Read
`niri msg outputs` after any replug.

As executed, and as it would run again for a replacement plug:

1. **Unplug the TV from the 5080's HDMI port and seat the dummy plug there.** No reboot:
   the driver probes on hotplug.
2. **Put the TV on a free DP port through the active adapter**, then check which name it
   claimed. See the trap above.
3. **Confirm the plug's sink arrived.** `niri msg outputs` should show its make and model
   and a real mode list. An unchanged no-EDID list (1024x768, 800x600, 640x480) means the
   plug is not presenting a sink.
4. **Flash 3456x2234@60 into the plug's EDID.** Custom modes cannot be set any other way
   on this driver — `custom-mode`, `modeline`, and cmdline `video=` all fail the atomic
   test for any non-EDID mode (verified 2026-08-20 down to a 71 MHz toy mode). Run, as
   root:
   `python3 subsystems/remote-desktop/2026-08-20_flash-plug-edid.py subsystems/remote-desktop/2026-08-20_plug-edid-3456x2234.bin`
   (restore = same script with `..._plug-edid-original.bin`; a new plug means dumping its
   factory EDID from `/sys/class/drm/<connector>/edid` first and re-deriving the patched
   image — the DTD layout is in the script's history). Then **unplug and reseat the
   dongle**: the sysfs `detect` reprobe updates the kernel's EDID copy but NVIDIA only
   rebuilds its mode list on a real hotplug. `niri msg outputs` must then show
   `3456x2234@59.991 (preferred)`, and `niri msg output HDMI-A-2 mode "3456x2234@59.991"`
   must commit without `TestFailed` in the niri journal.
5. **Rename the stream output in the config.** Every place `DP-2` appeared as the stream
   output moved together on 2026-08-20:
   - [`sunshine.nix`](../../modules/features/network/sunshine.nix) — the
     `video=DP-2:3456x2234@60e` kernel param dropped (the mode lives in the plug now)
     and the comment rewritten
   - `desktop/niri/config.kdl` — the `output "DP-2"` block became `output "HDMI-A-2"`,
     position and scale unchanged; the TV stays blockless on purpose (auto-placed next
     to DP-3, its old behavior)
   - `niri-desktops/plugin/Main.qml` — the `streamOutput` property
   - `niri-screencapture.nix` — the comment naming the parked outputs
   - `niri-colorpicker/eyedropper-builtin-loupe-picker.patch` — the capture filter skips
     `DP-1` and `HDMI-A-2` by exact name; the TV's DP-2 must NOT be skipped. Missing the
     stream output here is exactly how the picker regressed on 2026-08-19. A code-only
     patch edit leaves the cargo-vendor hash alone, but needs a rebuild.
   - `display-manager` — its roles map, `expectedModes`, parking coordinates and
     `stream-output` subcommand still name DP-2. **Deliberately not renamed on plug day:**
     another session had those files mid-edit. It is the one place the rename is still
     owed.
6. **Point Sunshine at it:** `output_name = HDMI-A-2`, and the same name in both halves of
   `global_prep_cmd`, then `systemctl --user restart sunshine`.
7. **On the Mac:** FPS stays 60 — this plug cannot carry the mode at 120 (no FRL). The
   120 Hz route, if ever wanted, is a DisplayID-block EDID on the plug behind an 8K-class
   active DP-to-HDMI adapter on a DP port (design doc, 2026-08-20 amendment).

Verified after execution: `Selected monitor [PNP(LLV) - WOIEYEK 4K120 - HDMI-A-2]` in the
log, mode 3456x2234@59.991 committed live, a 1728x1117-logical desktop, NVENC encoders,
no GBM or capture errors. Client-verified the same day: a Moonlight session from the
MacBook at native full-panel resolution looks native — exact point parity, no bars.

The topology this section built lasted one day: §3e moved the plug behind a DP adapter
for the 120 Hz experiment and gave this HDMI port to the TV. The procedure above stays
correct for a replacement plug; only the port names shift per §3e's map.

## 3e. Dongle-swap day — executed 2026-08-21

The 120 Hz experiment from the design doc's final amendment. The Cable Matters 102101
(8K-class active DP 1.4 → HDMI 2.1, HBR3 + DSC passthrough) arrived; the plug went
behind it on DP-2, and the TV took the 5080's HDMI port back on a plain cable — its
Plugable DP-to-HDMI adapter is freed entirely.

**The port map after the swap**, all four connectors on the 5080:

| Connector | What | Mode source |
|---|---|---|
| `DP-1` | parking output for hidden workspaces | cmdline force, 1024x768 |
| `DP-2` | dummy plug behind the Cable Matters adapter, stream output | the plug's reflashed EDID |
| `DP-3` | the LG | its EDID |
| `HDMI-A-2` | the VIZIO, plain HDMI cable | its EDID |

No naming trap fired: the plug chain claimed the TV's old DP-2, so the parking output
was never contested, and the TV's native EDID identity (`VIZIO, Inc E550i-B2
0x01010101`) arrived clean — the old adapter used to mangle it to Unknown.

**config.kdl needed no stream-block rename, by design.** The stream block matches the
plug by EDID identity (`PNP(LLV) WOIEYEK 4K120 0x03F92F10`), so scale 2.0 and the park
followed the plug from HDMI-A-2 to DP-2 with zero edits — the identity-matching bet
paid out on its first topology change. The TV block was renamed to identity matching
the same day, and its resting position corrected: its scale-1.5 change had left the
old -1920 x-offset from its native-width days, which put a 640-px dead gap between the
TV and the LG (see §3c for the numbers that replaced it).

**The name-based consumers all renamed** (the §3d step-5 list): `output_name` and both
prep halves in sunshine.conf, `Main.qml` `streamOutput`, the colorpicker patch's skip
list (now `DP-1`/`DP-2`; the TV's HDMI-A-2 must NOT be skipped), the
niri-screencapture and niri-desktops comments, and — closing the debt §3d recorded —
device-manager: its roles/expectedModes/parking already said DP-2 and became true
again, its `stream-output` prep was rewritten to the current two-command room
arrangement, and the TV gained a `tv` role so it stops grading amber.

**Gate 1 (adapter forwards the reflashed EDID) passed byte-exact:**
`/sys/class/drm/card1-DP-2/edid` compares identical to
`2026-08-20_plug-edid-3456x2234.bin`, and Sunshine selects
`[PNP(LLV) - WOIEYEK 4K120 - DP-2]` with NVENC encoders and no GBM errors.

**Gate 2's feared clamp does not exist here.** Before any reflash, the EDID's own
`3840x2160@119.880` committed on DP-2 — niri picked the full CEA 4:4:4 timing at
1186.81 MHz, 587 MHz past the plug's declared 600 MHz TMDS ceiling, with no
`TestFailed`. Behind this adapter nvidia-drm validates against the DP link, not the
downstream TMDS declaration, and the target 3456x2234@120 needs only 1003.52 MHz.

**The second reflash** puts 3456x2234@120 in a DisplayID 1.3 extension
(`2026-08-21_plug-edid-3456x2234-120.bin`: CVT-RB2, 3536x2365 total, VFP 117 /
VSync 8 / VBP 6, hsync+/vsync−, 1003.52 MHz), replacing the CTA extension — behind DP
the HF-VSDB and HDMI audio caps it carried stop mattering. The intent was for the @60
DTD to stay the preferred timing in the base block; the adapter had other ideas (below).

**The adapter refuses DDC writes, so flashing means seating the plug directly in an
HDMI port.** Through the adapter, EDID reads pass to the plug's EEPROM but the write
probe dies with EIO — the AUX-to-DDC bridge NAKs write transactions. The procedure
that worked (2026-08-21): TV cable out of the 5080's HDMI port, plug in, flash
(84 bytes, verified), plug back behind the adapter, TV back. The restore replug is
itself the real hotplug the driver needs to re-read the EDID.

**The adapter rewrites the base block when the CTA extension is absent.** With the
DisplayID image flashed, the EDID arriving at the driver is no longer byte-exact:
lacking an HDMI VSDB the adapter treats the sink as DVI-class (165 MHz TMDS), replaces
the 498.5 MHz @60 DTD with a synthesized 1920x1080@60 preferred, and zeroes the
2560x1440 DTD — while forwarding the DisplayID extension it does not parse untouched.
Net: the @60 Mac-shaped mode is gone, 1920x1080 is the connector's preferred, and
3456x2234@120 survives. This is why config.kdl pins the stream block's mode by name.

**Result: 3456x2234@120.000 committed live** — niri picked the exact RB2 timing
(1003520 kHz), no `TestFailed`, the mode held across a Sunshine restart, and Sunshine
selects `[PNP(LLV) - WOIEYEK 4K120 - DP-2]` with NVENC and no capture errors. All
three of the design doc's gates passed (the EDID-listed 3840x2160@119.88 committing at
1186.81 MHz before the reflash had already shown the driver validates against the DP
link, not the sink's TMDS declaration). The output now scans out at 120 permanently;
a session at 60 simply captures every other frame.

**The plug carries the three-timing image since later that night**,
`2026-08-21_plug-edid-120-60-4k60.bin`: the @120, the original Mac-shaped @60 CVT-RB
DTD, and the factory 3840x2160@60 (594 MHz CEA, taken verbatim from the original
EDID), all as DisplayID timings the adapter cannot strip (it rewrites only what it
parses, and it does not parse DisplayID). The Mac @60 is the fallback if @120 ever
stops committing — selectable by name, no cabling. All three verified in DP-2's mode
list after the flash, and the reseat doubled as the config-pin test: the output came
up at 3456x2234@120 unassisted against the adapter's 1080p preferred.

**The trade the DisplayID-only EDID makes: direct HDMI is now capped at 1080p.**
With no CTA extension there is no HDMI VSDB, and nvidia-drm treats the sink as
DVI-class (165 MHz TMDS) on a direct HDMI connection — observed live during the
flash seating: the mode list pruned to 1920x1080-and-below, the 498.5 MHz base DTD
included. The same 165 MHz logic the adapter applies to the base block, now applied
by the driver itself. Behind any DP connection none of this fires. So this plug is
now a behind-DP-adapter specialist; restoring direct-HDMI 4K means flashing the
CTA image (`2026-08-20_plug-edid-3456x2234.bin`) or the factory original back.

## 4. Pair the client

1. In Moonlight on the Mac, add this host by its MagicDNS name `nixos`, not its `100.x`
   address, which changes with every reinstall (§1 amendment). mDNS discovery is
   deliberately off (design doc §2), so it will not appear on its own.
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

**Moonlight shows the wrong desktop after a monitor blinked.** A hotplug ripple (a TV
powering on, a link retrain) can disconnect the stream output for a couple of seconds
mid-session. Sunshine's capture fails, it re-enumerates, and with `DP-2` momentarily
absent the name match falls through to the first connected output — the invisible DP-1
parking output (the machine's standing first-hit trap; this is its fifth catch, seen
live 2026-08-20). The stream keeps running, showing the wrong or an empty desktop, and
never recovers on its own. Fix: `systemctl --user restart sunshine`, reconnect the
client.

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
