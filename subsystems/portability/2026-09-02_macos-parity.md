# 2026-09-02_macos-parity.md: what of this machine a Mac can have, feature by feature

_Snapshot: 2026-09-02. Status: **assessment, no Mac host in this repo and none scheduled.**
Written so a macOS host can be added from this repo: read this first, then the
module headers and the subsystem records. The point of the record is that a feature's
intent is written down separately from the Linux mechanism that delivers it, so parity
work needs the intent and can ignore the mechanism. This file does that split once, for
every feature module and subsystem, and names the Mac replacement where one exists. Every
verdict is a reading of the modules as of this date, not a measurement on a Mac; the
"Open, unverified" section says what a Mac session should confirm first._

## Why this exists

The exit assessment beside this file (`2026-08-19_nix-exit-assessment.md`) costs leaving
NixOS for another Linux. This is the other direction: not leaving, but standing up a
second machine on macOS with as much of the same capability as macOS allows, from the
same repo and the same record. The two questions have different answers. Another Linux
keeps every mechanism and loses Nix. A Mac keeps the apps and the data and loses the
mechanisms, because the ones that matter most here are kernel features Apple does not
expose to users.

## How to read it

Each feature is one of four things on a Mac:

- **Runs as-is.** A native build exists and the app owns its own config, so the
  declaration transfers or is unnecessary.
- **Replaced.** A Mac-native tool does the same job, sometimes better. The intent
  transfers; the module does not.
- **Rebuild from the intent.** No Mac equivalent. The intent is in the module header and
  the subsystem record; the delivery is a Mac app to write (see "Building the missing
  pieces as Mac apps").
- **Nothing to port.** Linux plumbing the Mac does on its own and does not let you touch.

Where the module header and the subsystem doc disagree with this file, they win: they are
maintained, this is a snapshot.

## The short answer

The apps, the data, and the trading work all move. The security programme, the desktop,
the dictation stack and the system plumbing do not. That is about a third of the modules
and most of the subsystem record. Of the third, the security programme is the part that
cannot be rebuilt at all: putting a box around someone else's app, filtering its message
bus and syscalls, giving it its own network stack, and auditing every process at the
kernel are Linux capabilities with no user-level Mac equivalent. The desktop and the
dictation stack can be rebuilt as ordinary Mac apps, from their documented intent.

## The inventory

Module names are `modules/features/<dir>/<file>`; subsystem names are directories under
`subsystems/`.

### M1. Runs as-is

| Feature | Note |
|---|---|
| `browsers/brave` | Native. Settings record in `subsystems/browsers/` transfers. |
| `comms/discord`, `fastmail`, `thunderbird` | Native. Thunderbird's pane and xulstore customisation is Thunderbird-level autoconfig; it transfers. |
| `notes/obsidian` | Native, unboxed (see M3 for what that costs). |
| `office/libreoffice` | Native. |
| `passwords/bitwarden`, `keepassxc` | Native. |
| `gamedev/aseprite`, `blender`, `godot`, `tiled` | Native. |
| `production/audacity`, `furnace`, `gimp`, `inkscape`, `krita`, `lmms`, `obs-studio`, `pinta`, `resolve` | Native; Resolve is better on a Mac. |
| `media/calibre`, `vlc`, `yt-dlp`, `bgutil-pot` | Native. |
| `monitoring/btop`, `fastfetch`, `gdu`, `bandwhich` | Native. |
| `network/mosh`, `syncthing`, `tailscale` | Native. |
| `dev/git`, `lazygit`, `zed`, `shell` | Native; the zsh config transfers under Home Manager. |
| `ai/claude`, `grok-bot` | Native. Claude Code's global instructions and skills are in this repo and transfer. |
| `services/immich`, `restic` | Immich in a container; restic native. The backup plan in `subsystems/storage/` transfers minus the LUKS half. |
| `trading/*` (tws, ibgateway, thinkorswim, tradingview) | Native Mac apps. The platform itself: every pinned dependency ships an Apple Silicon wheel, NautilusTrader's needs macOS 15 and has no Intel build. |
| `hardware/argyllcms`, `bluetooth` | Native. |
| `input/web-configurators` | A Brave app window; transfers. |
| `desktop/fonts` | Fonts install anywhere; the fontconfig placement rules do not apply (see M4). |

### M2. Replaced by something Mac-native

| Feature | Mac | Better or worse |
|---|---|---|
| `security/opensnitch` | Little Snitch or LuLu | Better: they block by default, OpenSnitch here is observe-only. |
| `security/persistence` | BlockBlock and KnockKnock | The module is a port of these; use the originals. |
| `security/osquery` | osquery | Same. |
| `security/usbguard` | Apple's accessory approval prompt | Comparable. |
| `security/hidden-disks` | `diskutil` mount policy | Comparable, coarser. |
| `security/sops`, `store-verify`, `supply-chain` | nix-darwin for the Nix half; the signed system volume for the OS half | The Nix half transfers; the OS half is Apple's and not yours to verify. |
| `storage/file-manager` (Dolphin) | Finder | Loses the places sidebar design in `subsystems/file-management/`. |
| `media/loupe`, `papers` | Preview | Comparable. |
| `calculator`, `weather`, `desktop/font-viewer` | Calculator, Weather, Font Book | Comparable. |
| `monitoring/lm-sensors`, `filelight` | Stats or iStat Menus; DaisyDisk | Comparable. |
| `network/sunshine` | Screen Sharing, or Sunshine's Mac build | The EDID-flashed plug in `subsystems/remote-desktop/` is unnecessary: BetterDisplay makes virtual displays. |
| `printing` | CUPS | It is Apple's. |
| `input/caps-hyper` | Karabiner | Comparable. |
| `input/mac-keys` | Nothing | Unnecessary by definition. |
| `input/mouse-dpi`, `hardware/logitech` | Logi Options+ | Comparable. |
| `hardware/ddcutil` | BetterDisplay or Lunar for external displays | Comparable; Apple displays need none. |
| `virtualization/libvirt` | UTM, Parallels, or Apple's Virtualization framework | Comparable. `podman` works through its own VM. |
| `services/media-vault` (LUKS + btrfs) | An encrypted APFS volume | Comparable for the encryption; no btrfs scrub. |

### M3. Rebuild from the intent (no Mac equivalent)

| Feature | The intent, which is what transfers | Where it is written |
|---|---|---|
| `ai/voxtype` | Push-to-talk dictation on one key, a local model at Whisper-large accuracy, words mode, punctuation stripped, an overlay with a live waveform | The module header and its four `.patch` files |
| `desktop/system-settings`, `device-manager`, `storage/disk-manager`, `security/security-manager`, `privacy-indicator` | One settings window with sections for devices, storage, security, workspaces; a bar dot for live capture | `subsystems/system-settings/`, `device-management/`, `storage/`, `security/`, `app-design/` |
| `desktop/niri` and `subsystems/window-management/`, `keybinds/`, `recovery/`, `desktop-shell/`, `notifications/` | Scrolling tiling, per-display workspace sets, the keybind stack, session restore, notification routing and jump | Each subsystem's record |
| `subsystems/typography/`, `cursors/` | The per-app typography and cursor decisions | The records; the mechanism (fontconfig, cursor themes) does not apply |
| `security/confinement` (the door) | Contain everything outside a minimal trusted base; every box observable; three mechanisms for three process types | `subsystems/security/containment/`, read the status doc first |
| `security/auditd` + LAUREL, `network-log`, `log-archive`, `hardening` | Every process audited, every connection attributed, a decades-long flight recorder, kernel self-protection | `subsystems/security/logging/` and `security/plans/` |

For the last two rows the intent transfers but cannot be delivered on a Mac by a user.
The register's own comparison (`subsystems/security/plans/2026-08-30_security-register.md`,
section "What macOS has that we do not") holds in both directions: the Mac gives per-app
consent for camera, microphone, screen and a few folders, Keychain prompts naming the
app, and a hardware root of trust; it withholds the box, the bus filter, syscall
filtering, and kernel audit. An unboxed Obsidian on a Mac reads `~/.ssh` without a prompt.
The realistic Mac posture for an app that runs third-party plugins: turn the plugins off
(Obsidian's restricted mode), move the secrets out of reach (SSH key in the Secure
Enclave, which is register item E1 with the hardware built in), block outbound per app
(Little Snitch), and accept file access. A separate macOS user or a VM is the only thing
that matches what the box does, and both are heavy.

### M4. Nothing to port

`base/*` (boot, generations, zram, swapfile, earlyoom, low-memory-monitor, fstrim,
nixos-manager, boot-console-evidence), `power/*`, `audio/pipewire`, `mic-denoise`,
`mic-gain`, `mic-remote`, `hdmi-tv-sink`, `dev/nix-ld`, `envfs`, `desktop/gtk`, `qt`,
`mime`, `wallpaper`, `location`, `gaming/mangohud`, `hardware/nvidia`, `input/input-remapper`,
`wev`, `security/udisks-mounts`, and the subsystems `memory-management/`, `security/boot/`
and `typography/` (one `boot/` folder until 2026-09-04), `color-management/`, `window-capture/`, `audio/`, `power/`. The Mac does memory, swap,
trim, power, audio routing (CoreAudio; BlackHole or Loopback where routing is needed),
colour (ColorSync, which is the reference the colour saga was matching) and its own boot.
There is no NVIDIA, and most of the Steam library does not run.

## The security programme, specifically

Of the three rules in the containment status doc, on a Mac:

- **Rule 1 (contain everything outside a trusted base)** cannot be applied. The Mac's
  model is the inverse: every app has full authority, and a short list of resources is
  consent-gated. Coverage as this repo counts it is zero and stays zero.
- **Rule 2 (containment must be observable)** has nothing to observe. What can be
  observed is network, per app, with Little Snitch, and that is better than here today.
- **Rule 3 (three mechanisms for three process types)** collapses to one: nothing for GUI
  apps, nothing for the CLI, and system services are Apple's.

What does transfer from the programme is the register (`security/plans/`): every
item with a state, nothing left unstated. A Mac session should open a Mac register with
the same shape and the Mac's own rows, rather than porting this one.

## Building the missing pieces as Mac apps

Everything in M3 except the security rows is an ordinary Mac app to write, and each has a
clean macOS API. Dictation is the right first one because every piece maps directly:

| voxtype does | On a Mac |
|---|---|
| Push-to-talk on a global key (evdev) | A global event tap; Input Monitoring permission |
| Microphone capture (PipeWire) | AVAudioEngine; Microphone permission |
| Local recognition (Parakeet 0.6B via ONNX) | Apple's on-device speech API, the macOS 26 SpeechAnalyzer API, or the same Parakeet model through sherpa-onnx's Swift bindings |
| Typing the result (uinput) | Synthetic key events or paste; Accessibility permission |
| Overlay and sounds | A floating non-activating panel |

Two ways in: fork an open-source Mac dictation app (VoiceInk is one: Swift, local model,
push-to-talk) and bend it to the documented behaviour, or write it in Swift from scratch,
a few hundred lines for the core. The four patches here become the app's own code.

Practicalities for any Apple app: Xcode is required and runs only on a Mac, so the build
happens there; Claude Code can write the Swift and cannot compile it on the NixOS box.
Building and running your own apps locally is free; the paid developer account matters
only for notarising something distributed to others. Permissions are per app, prompted
once, revocable. A dictation app holds Input Monitoring and Accessibility, which together
mean it can read every keystroke and type anywhere: exactly the power the boxes here
withhold, granted on the Mac to an app you wrote and that the grant names.

## If a Mac host joins this repo

The structure is shaped for it: a Mac host beside the existing one, a `darwin` profile
that imports only the M1 modules, and nix-darwin plus Home Manager on the Mac. The first
pass is mostly telling modules which platform they are for: cross-layer modules (a NixOS
half and a Home Manager half in one file) need the NixOS half gated off on Darwin, and any
module that reads `osConfig.my.roles.graphical` or declares under `my.apps` needs a Darwin
path. A day or two before the Mac runs anything from the repo; the payoff is one repo,
one record, one update gate for both machines. Until then, `nix flake show` and `nix eval`
work on the Mac for reading the config, and the NixOS box can serve as a remote builder
over Tailscale so the Linux system is edited on the Mac and built here.

## Open, unverified

- Every verdict above is a reading of the modules, not a run on a Mac. The first Mac
  session should confirm M1 by installing, not by trusting this table.
- Whether Thunderbird's autoconfig customisation applies unchanged on the Mac build.
- Which of the M2 replacements actually cover the documented intent (the places sidebar
  design, the disk-health collectors) versus merely the app category.
- The trading platform's `flake.nix` is `x86_64-linux` only; on a Mac it is replaced by
  `uv` with Python 3.12 directly, since the wheels are native there. Unbuilt as of this
  date, so untested.
