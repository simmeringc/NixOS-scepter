<p align="center">
  <a href="docs/images/scepter-logo-light.svg">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="docs/images/scepter-logo-dark.svg">
      <img src="docs/images/scepter-logo-light.svg" alt="NixOS SCEPTER logo" height="120">
    </picture>
  </a>
</p>

<h1 align="center">Hardened NixOS System</h1>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/NixOS-unstable-5277C3.svg" alt="NixOS unstable">
  <img src="https://img.shields.io/badge/Nix-Flakes-5277C3.svg" alt="Nix Flakes">
</p>

> A [**scepter**](https://en.wikipedia.org/wiki/Sceptre) (also spelled *sceptre*) is a ceremonial
> staff carried by a ruling monarch as a symbol of royal authority. It can also refer figuratively
> to sovereignty or supreme power itself.

---

## Contents

1. [Getting started](#getting-started)
2. [How the system works](#how-the-system-works)
3. [Features](#features)
4. [Known limitations](#known-limitations)
5. [Why this paradigm](#why-this-paradigm)
6. [Repository layout](#repository-layout)
7. [The dendritic mechanics](#the-dendritic-mechanics)
8. [Conventions](#conventions)
9. [Toolchain and inputs](#toolchain-and-inputs)
10. [Everyday commands](#everyday-commands)

## Getting started

1. **Clone it to `~/nixos`:** the path the rebuild helpers and skills expect:
   `git clone https://github.com/simmeringc/NixOS-scepter ~/nixos`.
2. **Set your user name in the host file:** In `modules/hosts/nixos-scepter.nix`, or your
   own host file from step 3, set `my.user.name` to your login name, and
   `my.user.fullName` and `my.user.email` for git.
3. **Write your own host and hardware files:** Copy `modules/hosts/_template.nix.example`
   to `modules/hosts/<hostname>.nix`. For `hardware/<hostname>.nix`, follow
   `hardware/nixos-scepter.nix`: write the disko disk layout by hand, with your disk's
   serial, and let `nix-init.sh` add the hardware scan.
4. **Bring your own secrets:** Make an age key, put its public half in `.sops.yaml`, and
   create `secrets/secrets.yaml` with `sops`. Or set `my.security.sops.enable = false` in
   the host, along with `my.services.mediaVault.enable` and `my.storage.diskManager.enable`
   (`secrets/README.md`).

---

## How the system works

NixOS builds the whole machine from text files: which programs are installed, which
services run, the kernel, and the settings inside each app. You edit a file, run one
rebuild command, and the machine matches the file. A wiped machine rebuilds into the same
machine, and nothing on it changes until you change it. Five rules decide how Scepter
organizes those files.

1. **One flake is the single source of truth:** A *flake* is the file Nix starts from. It
   names every ingredient at an exact version and produces the finished machine. Scepter
   has one flake for every machine and user environment, so two machines cannot drift apart.
   *In Nix terms:* one `flake.nix`, with a `flake.lock` pinning every input revision.

2. **The file tree is the wiring (the dendritic pattern):** Saving a new `.nix` file under
   `modules/` puts it in the build. There is no import list to update, so no file is left
   out by mistake.
   *In Nix terms:* every `.nix` file except `flake.nix` is a `flake-parts` module,
   auto-imported by `import-tree`.

3. **Grouped by feature, not by layer:** One file owns one subject and does everything that
   subject needs. `features/network/syncthing.nix` opens the firewall ports and runs the
   sync daemon as the user, in one file, behind one switch.
   *In Nix terms:* feature-oriented, not `nixos/` vs `home/`. One feature file can configure
   the NixOS layer and the Home Manager layer for the same subject.

4. **Features offer switches; hosts flip them:** A feature file holds the real work and
   exposes one switch. A machine's file only picks switches: the line
   `my.gaming.steam.enable = true;` in `modules/hosts/nixos-scepter.nix` installs Steam, and
   the next machine uses the same line.
   *In Nix terms:* features declare `options.my.*`; hosts are thin files that set them.
   Reuse means importing the module and setting the option, never copying between hosts.

5. **Staged rollout:** The layers that can stop a machine booting are written switched off,
   then turned on one at a time, with a reboot in between. When boot breaks, only one thing
   has changed.
   *In Nix terms:* an advanced layer ships as a disabled feature and is enabled on its own.

Running a machine this way differs from a normal Linux setup. Settings are not changed in a
settings window or by hand on the machine. Every change is made in the repo and applied with
a rebuild. In Scepter, behavior lives in a feature module that declares an option, a host
turns the option on, and machine-specific config stays out of shared modules.

---

## Features

Each part below is a group of feature modules behind switches.

- **The layout:** 208 modules, with no import list, exposing 88 `my.*` switches. A host
  picks a profile, and the profile decides whether the same modules build a desktop
  workstation or a headless server. The user's dotfiles also apply on their own, on a
  machine that is not NixOS.
  *In Nix terms:* a profile sets `my.roles.graphical` and `my.roles.cli`, and features gate
  on roles. Home Manager runs inside the NixOS build and is also exposed as
  `homeConfigurations.<user>`.

- **An encrypted, signed boot:** The root disk is encrypted, the TPM2 chip unlocks it at
  boot without a passphrase, and the firmware starts only a bootloader and kernel signed
  with your own keys.
  *In Nix terms:* disko declares the LUKS2 + btrfs root in `hardware/nixos-scepter.nix`;
  `boot/tpm2-unlock.nix` unlocks it and `boot/secure-boot.nix` signs the chain with
  lanzaboote.

- **Updates you approve:** Nothing updates itself. A proposed update is built beside the
  running system without switching to it, compared against it, scanned for known CVEs, and
  held in quarantine until you merge it.
  *In Nix terms:* Security Manager builds each `flake.lock` bump on a candidate branch,
  diffs the closures (nvd, nix-diff), scans them (vulnix, grype), holds each flake input
  for 7 days by default, and merges only through `security-manager apply`.

- **Endpoint security:** Secrets are decrypted at activation and never stored in plaintext
  in the build. The kernel is hardened. The machine records what ran, what connected out,
  what was plugged in, and whether the installed system still matches what Nix built.
  Selected apps run confined, incoming files can be scanned offline in a sandbox before
  you open them, and one command rotates every credential the machine holds.
  *In Nix terms:* sops-nix; kernel and sysctl hardening; auditd with LAUREL; osquery
  persistence checks; a weekly `nix-store --verify --check-contents`; OpenSnitch;
  usbguard; nixpak confinement; the Security Manager ingest sandbox; `rotate-keys`.

- **Recovery:** Encrypted backups, a local binary cache of the built system so a
  reinstall needs no network, and a bare-metal
  [reinstall runbook](subsystems/portability/2026-09-03_root-reinstall.md).
  *In Nix terms:* restic to encrypted object storage
  ([backup plan](subsystems/storage/2026-08-08_backup-encryption-plan.md)), plus the
  disko layout and `nix-init.sh` for the rebuild.

- **The desktop:** The niri scrolling compositor and the Noctalia shell (bar, launcher,
  notifications, lock screen), with a System Settings app and 29 patches to upstream
  projects that fix or extend them.
  *In Nix terms:* `desktop/niri/` and `desktop/system-settings/` (a QML app). Each patch
  sits beside its module.

- **The applications:** About sixty desktop apps and command-line tools, covering development, AI
  tooling, communication, notes and office, media production, gaming and networking, each installed
  and configured from the repo instead of by hand.
  *In Nix terms:* each app is a feature module under `modules/features/<area>/`, switched on by the
  profile or the host.

---

## Known limitations

- **Confining apps is slow work:** Each app needs its own sandbox grants. Three of 59
  launchable apps run confined (Obsidian, Discord and Thunderbird); the rest run normally.
- **Every update needs a review:** Each input bump is reviewed by a person and waits out
  the quarantine, so a security fix arrives only when you pull it, a week later by default.
- **The desktop carries patches:** The 29 patches to niri, Noctalia and other upstream
  projects must be refreshed whenever those projects change.
- **Two sensors only watch:** OpenSnitch logs outbound connections without blocking them,
  and usbguard records devices without enforcing a policy.
- **The store check has a ceiling:** It catches drift and tampering by ordinary means, not
  an attacker with root who also rewrites the Nix database.

---

## Why this paradigm

Reasons 1 and 2 are why the machine runs on NixOS. Reasons 3 to 6 are why the config is
split into modules instead of one `configuration.nix`.

1. **Rebuild a whole machine from this repo:** The repo describes everything on the
   machine, down to the settings inside each program. On a blank disk, install NixOS, clone
   the repo, run one command, and the machine comes back as it was.
   *In this repo:* `nix-init.sh` regenerates the hardware scan and rebuilds. Home Manager
   applies the same idea to the home directory, so editor config, keymaps, shell setup and
   extensions come back too. Files an app rewrites on its own (history, caches, a theme
   picked in a GUI) stay mutable and out of Nix, and secrets are decrypted at runtime by
   sops with a private key kept out of the repo (*Application config: declarative vs
   app-managed*).

2. **Nothing changes until you change it:** Every input is pinned to an exact revision, so
   the same repo builds the same system tomorrow and next year. You run and review each upgrade,
   and each rebuild leaves the previous system in the boot menu to roll back to.
   *In this repo:* `flake.lock` holds the pinned revisions, input updates go through the
   Security Manager quarantine and review, and the automatic garbage collection keeps old
   generations so the rollback entries survive (*Everyday commands*).

3. **Scale:** No file may assume there is only one host. The repo is meant to manage every
   machine and user environment.
   *In this repo:* features are written host-agnostic, and each machine's facts live in
   `modules/hosts/`.

4. **Reuse over duplication:** A feature wanted on two machines is written once, and the
   machines set the parts they need differently. Pasting it twice means fixing every
   future bug in it twice.
   *In this repo:* hardware-agnostic features with per-host overrides, not copy-pasted
   blocks between machines.

5. **Built for AI edits:** An agent edits a small single-subject file safely and a sprawling
   one badly.
   *In this repo:* small single-concern modules, a pre-commit hook that rejects
   documentation drift (`.githooks/pre-commit`), and 103 dated records across 30
   subsystems that explain each decision.

6. **Auditability:** `nix flake check` validates the whole configuration before anything
   is built.
   *In this repo:* auditd and osquery record what ran and what persisted, and a weekly
   re-hash of the store reports any path whose contents no longer match the build.

---

## Repository layout

Three words have fixed meanings here:

- The **system** is the whole machine: one flake, one `nixosConfiguration`.
- A **subsystem** is one part of it that owns a concern end to end, such as display color,
  window management, security or storage. `modules/features/` holds its code, and
  `subsystems/<name>/` holds its plans, results and evidence.
- A **module** is one `.nix` file declaring one concern. A host enables it with an option.

```
~/nixos/
├── flake.nix                     # thin entrypoint: inputs + flake-parts mkFlake + import-tree
├── flake.lock                    # the resolved revision of every input
├── nix-init.sh                   # bootstrap: regenerate the hardware scan, then rebuild
├── README.md                     # this file
├── LICENSE                       # MIT, for everything not covered by THIRD-PARTY.md
├── THIRD-PARTY.md                # upstream patches and vendored files, each under its own license
├── .githooks/                    # pre-commit gitleaks gate, armed by dev/git.nix
├── .sops.yaml                    # sops rules: the age PUBLIC key. The private key is never here
├── secrets/                      # sops-encrypted secrets; only the README is published
│   └── README.md                 # the ciphertext is not published; what it holds, how to supply yours
├── hardware/                     # per-host hardware facts + disko disk layout, OUTSIDE modules/ so import-tree skips them
│   └── nixos-scepter.nix         # this machine: the generated scan + the authored disko layout; never shared between hosts
├── modules/                      # the dendritic tree: every .nix here is auto-imported, no manual wiring
│   ├── flake/                    # flake-level wiring, not feature config
│   │   ├── dendritic.nix         # declares flake.modules.<class>.<name>, the storage option
│   │   ├── systems.nix           # systems = [ "x86_64-linux" ]
│   │   ├── fmt.nix               # formatter = nixfmt
│   │   └── shells.nix            # perSystem devShells: nixd, statix, deadnix, nvd
│   ├── features/                 # one concern per file, in folders named for the concern
│   │   ├── ai/                   # grok, claude/ (Claude Code and its skills), voxtype/ (dictation)
│   │   ├── audio/                # pipewire, capture gain, the processed mic, the network mic, the 50% sink default
│   │   ├── base/                 # the system baseline; most files merge into modules.nixos.base
│   │   ├── boot/                 # my.boot.*: tpm2-unlock (the root opens without a prompt), secure-boot (lanzaboote)
│   │   ├── browsers/             # brave, the only one
│   │   ├── calculator/           # gnome-calculator, the only one
│   │   ├── comms/                # discord + thunderbird (mail and calendar)
│   │   ├── desktop/              # desktop-neutral bits (fonts, gtk, qt, mime, text-editor, user-dirs), then niri/ and the app folders
│   │   ├── dev/                  # git, lazygit, nix-ld, envfs; shell/ holds zsh, ghostty
│   │   ├── gamedev/              # my.gamedev.enable: godot, aseprite, tiled, blender
│   │   ├── gaming/               # steam (my.gaming.steam)
│   │   ├── hardware/             # nvidia, bluetooth, logitech, argyllcms, ddcutil (my.hardware.*)
│   │   ├── home-manager/         # the Home Manager baseline (stateVersion, self-management)
│   │   ├── input/                # peripheral tuning: remaps, mouse DPI, vendor config pages
│   │   ├── media/                # vlc, loupe, papers, calibre, yt-dlp
│   │   ├── monitoring/           # btop, nvtop, lm-sensors, bandwhich, gdu, filelight, fastfetch, ram-alert
│   │   ├── network/              # mullvad, proton, tailscale, taildrop, mosh, syncthing, sunshine
│   │   ├── notes/                # obsidian
│   │   ├── office/               # libreoffice
│   │   ├── passwords/            # bitwarden and keepassxc
│   │   ├── power/                # my.power.* policy: performance, idle, per-device savers
│   │   ├── printing/             # printing
│   │   ├── production/           # my.production.enable: video, audio, music, image, vector, stream
│   │   ├── profiles/             # my.profiles.*, which set my.roles.*: the host-facing knob
│   │   ├── security/             # sops, auditd, usbguard, opensnitch, security-manager/, confinement/, key-rotation/
│   │   ├── services/             # self-hosted: immich, restic, media-vault
│   │   ├── storage/              # the disks and what is on them
│   │   ├── trading/              # my.trading.enable: the jvm contract, broker apps, tradingview
│   │   ├── virtualization/       # libvirt + podman
│   │   └── weather/              # mousam (Open-Meteo, the same service as the bar)
│   └── hosts/                    # thin composers: one file per machine
│       ├── mkHost.nix            # flake.lib.mkHost: the shared host wiring
│       ├── nixos-scepter.nix     # this machine: picks a profile, flips host my.* options
│       ├── home.nix              # flake.homeConfigurations.<user>, the standalone door
│       └── _template.nix.example # copy to <hostname>.nix to add a host (inert .example)
├── subsystems/                   # the record of each one: plans, results, evidence
│   ├── adjutant/                 # a planned resident system assistant: voice, face and reasoning
│   ├── app-design/               # the style guide for applications written here, one folder per stack
│   ├── audio/                    # the mic chain, its gain, and the playback baseline
│   ├── browsers/                 # the default browser, and which of its settings Nix can own
│   ├── color-management/         # display color on the wide-gamut panel: clamp, matrices, measurements
│   ├── communications/           # mail, calendars and contacts in one declared client
│   ├── cursors/                  # the pointer theme and size
│   ├── desktop-shell/            # the bar, launcher, notifications and lock screen
│   ├── device-management/        # session peripherals: displays, sound, mic, bluetooth, streams
│   ├── documentation-maintenance/ # keeping the repo prose accurate
│   ├── file-management/          # the file manager and its sidebar
│   ├── keybinds/                 # keypress handling at every layer, and the cheatsheet
│   ├── memory-management/        # out-of-memory handling: tiers, tuning, measurements
│   ├── monitoring/               # tools that report what the machine is doing, and their cost
│   ├── network/                  # the tailnet and commercial VPNs: exposure, rejoin, tailcat, VPN rules
│   ├── nixos-operations/         # how Nix works here, what the system contains, and the app that shows it
│   ├── notifications/            # how every user-facing event reaches the desktop
│   ├── portability/              # bare-metal rebuilds, the cost of leaving Nix, macOS parity
│   ├── power/                    # idle, lock, suspend and shutdown
│   ├── recovery/                 # restoring a session after a reboot
│   ├── remote-desktop/           # driving this desktop from another machine over the tailnet
│   ├── security/                 # endpoint security: plans, protocols, containment, logging, key rotation, boot chain
│   ├── storage/                  # where data lives, how it is encrypted, and its copies
│   ├── system-settings/          # the System Settings app for every settings and monitoring page
│   ├── terminal/                 # the terminal emulator, multiplexer and shell
│   ├── typography/               # installed fonts and text rendering, including the boot console
│   ├── virtualization/           # guest operating systems, per OS and version
│   ├── weather/                  # local weather without location tracking
│   ├── window-capture/           # screenshots and screen recording
│   └── window-management/        # the niri desktop: workspaces, rendering, window behavior
└── backlog/                      # candidate work, not scheduled
    ├── 2026-06-21_recommendations.md          # apps, tooling and hardening to consider; done items struck out
    ├── 2026-07-05_future-considerations.md    # architecture and organization questions worth revisiting
    ├── 2026-08-13_macos-app-migration.md      # the macOS-to-Linux application and capability gap map
    ├── 2026-08-19_staged-rollout.md           # the advanced boot and storage layers, and the order they land in
    ├── 2026-08-26_job-watcher-app.md          # a manager for the periodic timers
    ├── 2026-08-26_mac-camera-as-webcam.md     # a client machine's camera as a local V4L2 webcam
    ├── 2026-08-28_macos-pointer.md            # a macOS-like pointer: theme candidates and sizing
    ├── 2026-08-29_nixpak-audit.md             # an audit of the nixpak sandbox code paths in use
    └── 2026-09-04_impermanence.md             # an ephemeral root: what it would take, and why it was declined
```

**Rules of the tree:**

- A file's location is documentation, not wiring. `import-tree` imports the whole
  `modules/` directory at any depth, so files can move freely to reflect intent.
- **`flake.nix` and `default.nix` are entry points, not modules:** The host file is named
  for the host, never `default.nix`, because it is a module and must be auto-imported.
- Each machine's hardware file (`hardware/<hostname>.nix`) holds the generated hardware
  scan and the root disk's disko layout. These files live **outside `modules/`** because
  they are plain NixOS modules, not flake-parts modules, so import-tree must not load them.
  `mkHost` imports the right one by path. Never share one between hosts.
- The pre-commit hook checks that the tree lists every folder under `modules/features/`,
  every subsystem and every backlog file, in `LC_ALL=C ls` order.

---

## The dendritic mechanics

A *module* is one `.nix` file describing one concern. Nix reads every module, merges them
into one description of the machine, and builds it. The layout rests on three
rules. Every file is a module, modules that share a name merge into one, and features
expose options that hosts set.

### Every file is a flake-parts module

`flake.nix` declares the inputs and hands the `modules/` tree to `import-tree`:

```nix
# flake.nix  (thin entrypoint, illustrative)
{
  inputs = {
    nixpkgs.url      = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url  = "github:hercules-ci/flake-parts";
    import-tree.url  = "github:vic/import-tree";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # The other inputs, each with inputs.nixpkgs.follows = "nixpkgs": sops-nix (secrets),
    # nixpak (application confinement), disko (the disk layout), lanzaboote (Secure Boot).
    # The real file says above each one why it is here.
  };

  outputs = inputs@{ flake-parts, import-tree, ... }:
    flake-parts.lib.mkFlake { inherit inputs; }
      (import-tree ./modules);
}
```

`flake-parts` lets many small files each contribute part of the flake's output.
`import-tree` hands it every `.nix` file under `modules/`, recursively. Each module can
define `flake.nixosConfigurations`, `perSystem` outputs, custom options and more, and
because they all merge, one feature can contribute to several places at once.

### Module storage: `flake.modules.<class>.<name>`

`modules/flake/dendritic.nix` declares one option:

```nix
flake.modules = <lazyAttrsOf (lazyAttrsOf deferredModule)>;
#               outer key: class (nixos | homeManager | darwin); inner key: name
```

The *class* is the layer: `nixos` for the machine, `homeManager` for the user's home
directory. The *name* is the aspect, a label chosen by whoever writes the file.

Feature files store their config there: `flake.modules.nixos.<name>` for system config,
`flake.modules.homeManager.<name>` for user config. The leaves are **`deferredModule`**, so
many files may write to the same name and Nix merges them into one module. The baseline
files `base/{nix,boot,locale,networking,users}.nix` all write to `flake.modules.nixos.base`
and become one "base" aspect. Folder location does not decide the name:
`base/generations.nix` sits beside them but writes its own `flake.modules.nixos.generations`.

```nix
# modules/features/base/boot.nix
{ flake.modules.nixos.base = { boot.loader.systemd-boot.enable = true; }; }
# modules/features/base/locale.nix
{ flake.modules.nixos.base = { time.timeZone = "America/Denver"; }; }
# these two (and the other base baseline files) merge into one modules.nixos.base
```

A cross-layer feature writes to `flake.modules.nixos.foo` *and*
`flake.modules.homeManager.foo` in the same file.

> Use `flake.modules.<class>.<name>`, **not** the older `flake.nixosModules.<name>`.
> The former merges by name and is the dendritic form; the latter needs a unique key per
> file and does not merge.

### Features declare options; hosts set them

An *option* is a named setting a module declares, with a type, a default and a
description. Any other file may then set it. Scepter keeps its own options under `my.*`,
apart from the thousands NixOS defines. A feature module owns its concern and exposes a
switch in that namespace:

```nix
# modules/features/desktop/options.nix + desktop/niri/niri.nix  (illustrative, condensed)
{
  flake.modules.nixos.desktop = { config, lib, ... }:
    let cfg = config.my.desktop;
    in {
      # NixOS-layer option that any host can flip (options.nix):
      options.my.desktop.environment = lib.mkOption {
        type = lib.types.enum [ "niri" "headless" ];
        default = "niri";
        description = "Which desktop this host runs.";
      };

      # The desktop itself gates on it (niri.nix):
      config = lib.mkIf (cfg.environment == "niri") {
        programs.niri.enable = true;
        services.greetd.enable = true;
      };
    };
}
```

```nix
# modules/hosts/nixos-scepter.nix  (thin: pick a profile, point at hardware, flip host facts)
{ config, ... }:
{
  flake.nixosConfigurations.nixos-scepter = config.flake.lib.mkHost {
    hostname = "nixos-scepter";
    hardware = ../../hardware/nixos-scepter.nix;
    modules = [
      {
        my.user.name = "simmeringc";            # the primary user, read by every module
        my.profiles.workstation.enable = true;  # desktop + GUI apps + full dev
        my.hardware.nvidia.enable      = true;  # host hardware (not implied by profile)
        my.desktop.environment         = "niri";
      }
    ];
  };
}
```

Features are reusable structure; a host is a short list of choices. The wiring shared by
every machine lives in `mkHost` (*Profiles, roles, and hosts*), so a second host is another
short file that sets the same options.

### Cross-layer features

When a concern spans the system and the user session, both halves go in the same feature
file. `network/sunshine.nix` is the example: remote desktop needs a system service, udev
rules and an audio sink, plus a small user service inside the session, and one file behind
one option covers all of it.

### Home Manager integration

NixOS describes the machine: the kernel, the drivers, the services, the installed
programs. It stops at the home directory. Home Manager applies the same idea inside `~`:
dotfiles, shell setup, editor settings and per-user services, declared in the same language
in this repo.

A driver, a daemon, a firewall port or a system font is NixOS. A config file under `~`, a
user service or an app's own settings is Home Manager. Anything that needs both is one
feature file with both halves (*Cross-layer features*).

Home Manager runs as a **NixOS module** here, so one `nixos-rebuild` activates both layers.
User config is written as `flake.modules.homeManager.<name>` modules, and `mkHost` imports
them into `home-manager.users.<user>`, where `<user>` is the host's `my.user.name`.

The same modules are also exposed as a standalone output, one per host user,
`flake.homeConfigurations.<user>` (`modules/hosts/home.nix`), so the dotfiles apply on a
machine that is **not** NixOS:

```bash
home-manager switch --flake ~/nixos#<user>
```

The standalone output manages only the user layer; drivers, services and system fonts stay
with the host OS. It is wired for `x86_64-linux`; a Mac needs `aarch64-darwin` and a
`/Users/<user>` home directory.

Integrated Home Manager gives every user module **`osConfig`**, the evaluated NixOS config,
so the user layer reads what the machine decided instead of restating it (for example,
gating a GUI app on `osConfig.my.roles.graphical`). The standalone output has no system
config, so `home.nix` passes a stub `osConfig` holding `my.roles` (both on) and the host's
`my.user`. A Home Manager module that reads any other system option through `osConfig` must
give it a default with `or`, such as `osConfig.my.desktop.environment or "gnome"`; a bare
access breaks the `homeConfigurations` output. The worked example is
`desktop/niri/notification-jump/notification-jump.nix`.

### Profiles, roles, and hosts

A host picks a **profile**, and the profile sets **roles** that features gate on. A profile
describes the machine ("a workstation"). A role is a capability that follows from it ("has a
screen"). Features check the role, never the profile name, so a new profile touches no
feature.

- **Profiles** (`modules/features/profiles/profiles.nix`) are the host-facing switch:
  `my.profiles.workstation.enable` (desktop, GUI apps and the full dev toolchain) and
  `my.profiles.server.enable` (CLI dev toolchain and networking, no GUI).
- **Roles** follow from the profile: `my.roles.graphical` (set by `workstation`) and
  `my.roles.cli` (set by either profile).
- **Features gate on a role:** A NixOS feature reads `config.my.roles.*`; a Home Manager
  feature reads `osConfig.my.roles.*`. `pipewire.nix` is `lib.mkIf config.my.roles.graphical`;
  `discord.nix` is `lib.mkIf osConfig.my.roles.graphical`.

Host-specific hardware and services (NVIDIA, Tailscale, libvirt) keep their own
`my.<area>.<name>.enable` switches, set per host, since a profile cannot know a machine has
an NVIDIA GPU. A finer switch for a profile-driven feature is a `my.<area>.<name>.enable`
option that defaults from its role.

**`mkHost`** (`modules/hosts/mkHost.nix`) builds each host. It assembles a `nixosSystem` from
every nixos-class module, integrates Home Manager, imports every homeManager-class module
into the primary user, and applies the shared defaults (`stateVersion`, the Home Manager
`backupFileExtension`). It takes `{ hostname, hardware, system ? "x86_64-linux", modules ? [ ] }`.

**Adding a host:**

1. `cp modules/hosts/_template.nix.example modules/hosts/<hostname>.nix` and edit it: set
   the hostname and `my.user.name`, pick a profile, and set host-specific switches.
2. On the new machine, generate its hardware scan, or run `bash ~/nixos/nix-init.sh`, which
   does this and rebuilds:
   `sudo nixos-generate-config --show-hardware-config > ~/nixos/hardware/<hostname>.nix`
3. `git add` the new files (the flake cannot see untracked files).
4. `sudo nixos-rebuild switch --flake ~/nixos#<hostname>`.

---

## Conventions

- **Document as you go:** Every file and every non-obvious choice is commented in plain
  English (*Documenting & comments*).
- **Avoid em dashes** in code, comments and docs; use periods, commas, colons or
  parentheses.
- **Store modules under `flake.modules.<class>.<name>`:** (*Module storage*). Write to an
  existing `<name>` to merge into that aspect; pick a new `<name>` for a new aspect.
- **Never name a real module `default.nix`:** It is an entry point, not a module.
- **All custom options live under `my.*`:** (`my.desktop`, `my.storage`, `my.security`).
  Never add a second namespace.
- **One concern per file:** A file that does two unrelated things gets split.
- **Organize folders by concern, never by module class:** (*File and folder conventions*).
- **Prefer a `programs.*` module over a bare package** when one exists, so the config is
  declarative (*Application config*).
- **Keep user software at the user level:** User apps are `flake.modules.homeManager.*`
  features; a system-level `programs.*` is only for what must be system-wide.
- **Give `osConfig` reads beyond `my.roles` and `my.user` a default** with `or`, such as
  `osConfig.my.desktop.environment or "gnome"`, or the standalone `homeConfigurations`
  output stops evaluating (*Home Manager integration*).
- **Never write the user name:** Modules read `config.my.user.name` and
  `config.my.user.home` (NixOS) or `config.home.username` and `config.home.homeDirectory`
  (Home Manager). The host file sets `my.user` once.
- **Compose with `mkDefault` and `mkForce`:** Features set defaults with `lib.mkDefault`,
  hosts override with plain values, and `mkForce` is used only with a comment saying why.
- **Hosts hold no package lists:** A host declares features and host facts (hostname,
  hardware, disk). Packages belong to the feature.
- **Keep `flake.nix` thin:** It only hands `modules/` to import-tree.
- **Keep the boot layers:** disko, LUKS with TPM2 unlock and lanzaboote are on in the host
  file. Do not switch one off, and do not add a boot layer speculatively.
- **Never bump `system.stateVersion`:** Changing it is a migration, not a cleanup.
- **Keep the passwordless `nixos-rebuild` rule** for `my.user.name` (`base/users.nix`). The
  agent workflow depends on it.
- **Pin and root the toolchain of every project we own:** (*Per-project toolchains*).
- **Read the host file before changing a feature,** to see what is enabled.
- **Never hand-edit the generated scan half of `hardware/<host>.nix`:** The disko half is
  written by hand.
- **Verify with `nix flake check` and `nixos-rebuild build`** before calling a change done,
  and report failures with their output.
- **Format and lint before calling a change done:** `nix fmt`, `statix check`, `deadnix`
  and `nix flake check`, all in the dev shell.
- **Scan for secrets before every commit:** The Nix store is world-readable and git keeps
  history, so a committed secret stays exposed after it is removed. Review
  `git diff --cached` for tokens, API keys, passwords, private keys, `.credentials.json`
  and keyring material. A secret the config needs goes through sops-nix
  (`security/sops.nix`: encrypted in `secrets/secrets.yaml`, decrypted to `/run/secrets` at
  activation), never as plaintext. When unsure, leave it out and ask.

### Documenting & comments

Modules are small and edited by people and agents with little surrounding context, so
**the comments are the context.** They are part of the code.

**Every module file must:**

1. **Open with a header comment** stating the concern the file owns and any non-obvious
   reason. One to three lines for an ordinary module; longer only for the reasons that stop
   someone breaking it. A subject that needs paragraphs gets a `subsystems/` record.
   ```nix
   # TPM2 unlock of the encrypted root: no passphrase at boot on this machine, the
   # passphrase everywhere else.
   ```

2. **Document every option it declares:** Every `lib.mkOption` has a `description`, plus
   an inline comment when the intent is not obvious from it.

3. **Explain why, not what:** `# enable firefox` above `programs.firefox.enable = true` is
   noise. Trade-offs, ordering constraints, upstream quirks and surprises get a comment:
   ```nix
   services.pulseaudio.enable = false;  # PipeWire replaces it; both on = broken audio
   ```

4. **Comment host choices that are not self-evident:** A bare
   `my.desktop.environment = "niri";` needs nothing; a choice with a reason gets the reason.

5. **Flag load-bearing lines:** A line that matches an upstream default, preserves
   behavior or must not be removed says so (the passwordless-sudo note in `base/users.nix`),
   so nobody cleans it up by mistake.

6. **State the claim and point at files, never into them:** A comment says what it needs in
   its own words. When the full story lives elsewhere, it names the file and stops. It
   never cites a location inside a document: no README sections, no section numbers. A
   file pointer fails loudly on a rename; a section coordinate silently points at the
   wrong place. The pre-commit hook rejects both forms. A document may number its own
   sections for itself.

7. **Keep history in git, not in comments:** No dates, no record of what was tried or
   removed. Describe the code as it is. History that matters goes in the subsystem's record.

A comment that no longer matches the code is a bug, fixed in the same edit as the code. A
feature that ships disabled says at the switch why it is off and what enabling it needs.

**Keep this README and `subsystems/` true in the same commit as the change.**

- A new flake output, `my.*` option, convention or command updates the mechanics, the
  commands and the affected `subsystems/` record.
- A new feature folder, subsystem or backlog file adds its line to the layout tree.
- A tree line is a path and a short label (about 85 characters), never a paragraph.
- Sections are referenced by name, never by number, and only from inside this file.
- No README line exceeds 120 characters outside fenced code blocks.
- Do not invent documentation for a change that affects nothing documented.

### File and folder conventions

The naming rules are global and live in `~/.claude/CLAUDE.md` (source:
`modules/features/ai/claude/CLAUDE.md`): lowercase kebab-case for everything, and a date,
when a file takes one, is ISO and leads the filename
(`subsystems/recovery/2026-08-15_niri-session-restore.md`). Scepter adds the rules below.

**A leading `_` marks a non-module inside `modules/`.** import-tree skips `_`-prefixed
paths, so `_claude-desktop-package.nix` (a `callPackage` derivation) does not break
evaluation. Use it for package derivations and templates. Everything else under `modules/`
must be a flake-parts module.

**Exceptions to kebab-case:** the `.qml` files under `desktop/niri/niri-desktops/plugin/`,
`desktop/system-settings/` and `security/privacy-indicator/plugin/` are PascalCase because
the QML engine resolves a type from its filename; `mkHost.nix` is camelCase because it
declares `flake.lib.mkHost`; `SUMMARY.md` and `SKILL.md` are found by exact name. Vendored
content keeps its upstream naming (`ai/claude/skills/prompt-master/`, `dev/shell/p10k.zsh`).

**Everything under `subsystems/` and `backlog/` starts with an ISO date**, the date the file
was first written, never changed afterward. The only undated names are ALLCAPS files that
tools read by exact name (`SUMMARY.md`, `NOTES.md`). Modules and this README are undated.
The dated run directories are `subsystems/security/outputs/<date>/`,
`subsystems/storage/outputs/<date>/`, `subsystems/color-management/measurements/<date>/`
and `subsystems/audio/measurements/<date>/`: a date-only name, `NN-` stage prefixes inside,
and an ALLCAPS entry point.

Folder structure is documentation (import-tree ignores nesting):

- **Name folders by concern, not by module class:** `audio/`, `desktop/`, `dev/`, `comms/`,
  `ai/`. No `home/` or `nixos/` buckets; the class is in each file's
  `flake.modules.<class>` declaration.
- **Keep the two baselines separate:** The system baseline is `base/` (boot, locale,
  networking, nix, users, merging into `modules.nixos.base`). The Home Manager baseline
  (state version, self-management) is `home-manager/`.
- **Put a module and its data files in one folder, with the module inside it:** The module
  references the data by relative path: `ai/claude/claude-code.nix` beside
  `ai/claude/CLAUDE.md`. Name the module for the folder or the tool, never `default.nix`.
- **A lone module with no data files may sit flat** as `concern/<tool>.nix`, and gets a
  folder once it has companion files.
- **One tool per file when the tools are independent:** Standalone tools that share no
  configuration get one file each, named for the tool (`browsers/`, `comms/`,
  `production/`, `monitoring/`). A new GUI app goes in the genre folder it belongs to, or a
  new genre folder; there is no catch-all `apps/` bucket. Several tools share a file only
  when they form one concern: a configured integration layer (`dev/shell/shell-tools.nix`,
  where each tool hooks into zsh) or parts used together (`niri/niri-screencapture.nix`,
  `niri/niri-clipboard.nix`). If one tool can be dropped without touching the others, they
  are independent. A bare `home.packages = [ a b c ]` with no shared config marks a bucket.

### Application config: declarative vs app-managed

App config under `~` falls into three buckets, and only one belongs in Nix.

- **Authored config (declare it):** what you write and want reproducible, such as a
  package choice, a global `CLAUDE.md`, editor settings, keymaps and extensions.
- **App-maintained state (leave it):** files the app rewrites itself, such as history,
  caches and live preference toggles. They stay mutable and out of Nix.
- **Secrets (never in Nix):** tokens and credentials. The Nix store is world-readable, so
  a secret linked from it is exposed. Let the app write them at runtime, or, when the
  config consumes the secret (service credentials, not human logins or app-managed OAuth
  tokens), declare it through sops-nix (`security/sops.nix`).

For a config file the app rewrites live (theme, model, window state):

- If the Home Manager module offers a **writable merge** (such as
  `programs.zed-editor` with `mutableUserSettings = true`, which merges declared settings
  into the real file and leaves it writable), use it.
- If the module only writes a **read-only symlink** and the app rewrites that file (such as
  `programs.claude-code`'s `settings.json`), leave the file app-managed and declare only the
  parts the app does not rewrite (package, `CLAUDE.md`).

**When an app rewrites its own settings file but some keys must never drift, pin those keys
in a system policy file the app merges, and leave the user's file alone.** Claude Code's is
`/etc/claude-code/managed-settings.json` (written via `environment.etc`), whose keys override
the user's `settings.json`. `modules/features/ai/claude/` is the worked example and the only
place the pinned keys are listed. It declares the package, the global `CLAUDE.md` and the
`commands/`, `skills/` and `scripts/` directories, pins policy in managed settings, and leaves
`settings.json`, session state, history, caches and `.credentials.json` alone.

**Authored config we edit often is an out-of-store symlink to the repo, so edits are live.**
The global `CLAUDE.md` is linked with Home Manager's `config.lib.file.mkOutOfStoreSymlink`,
so `~/.claude/CLAUDE.md` points at the working-tree file and an edit applies with no rebuild.
The cost: the file's content is not pinned in the store, so it depends on git and on the
repo being checked out at `~/nixos`, and the link dangles where the repo is absent. A file
that must work without the repo uses the store-copy form (`context = ./CLAUDE.md`) instead.

### Display scaling: fix it at the compositor, never per app

No per-app scale environment variables. `QT_SCALE_FACTOR`, `GDK_SCALE` and similar
multiply with the output scale: an explicit 1.5 on a 1.5 display gives 2.25x. An X11 app at
the wrong size means an output scale is wrong; fix the output, not the app's wrapper. X11
clients share one global `Xft/DPI` that xwayland-satellite derives from the smallest scale
across all outputs, invisible ones included
(`subsystems/device-management/2026-08-19_display-scaling.md`).

### Per-project toolchains: pin the flake, then root it with direnv

Everything this repo installs follows `nixos-unstable`, so an input bump can move a tool
under a project mid-flight. A Godot minor release, for example, migrates a scene in place.
Pinning in the system config would freeze the whole machine for one project.

**A project we own that depends on a specific tool version pins it in its own repo,** with
four pieces:

- `flake.nix` with `inputs.nixpkgs.url` pinned to an explicit **rev**, not a branch. A
  branch pin moves on the next `nix flake update`.
- `flake.lock`, committed: the hash of what was resolved.
- `.envrc` containing `use flake`, so direnv puts the pinned tool first on `PATH` inside
  the directory.
- `.direnv/` and `result*` in `.gitignore`.

A project flake stays standalone: a plain `devShells.${system}.default` for the one system
it builds on, without `flake-parts` or `import-tree`.

**Then run `direnv allow` once in the directory.** Until then the pin is not a garbage
collection root and can be collected. `direnv allow` registers the dev shell profile as a
real GC root (`subsystems/nixos-operations/reference/2026-08-19_direnv-gc-roots.md`).

**Only allow our own repos.** `direnv allow` lets a directory's `.envrc`, arbitrary shell,
run on every `cd`. Read a cloned third-party `.envrc` before allowing it.

The `dragonstar` Godot project is the worked example: it pins a nixpkgs rev in its own repo,
and the system Godot in `gamedev/godot.nix` stays on unstable.

Additional information for agents editing this repo is in
[CLAUDE.md](modules/features/ai/claude/CLAUDE.md).

---

## Toolchain and inputs

**Core.** Flakes and the NixOS module system, plus:

- [flake-parts](https://flake.parts/) ([repo](https://github.com/hercules-ci/flake-parts)):
  the module system that structures the flake (`mkFlake`, `perSystem`, `flake.*`).
- [vic/import-tree](https://github.com/vic/import-tree): auto-imports every file under
  `modules/`; the `import-tree ./modules` in `flake.nix`.
- [Home Manager](https://github.com/nix-community/home-manager)
  ([manual](https://nix-community.github.io/home-manager/)): the user environment,
  integrated as a NixOS module (*Home Manager integration*).
- [NixOS options search](https://search.nixos.org/options) and
  [Home Manager options search](https://home-manager-options.extranix.com/): check option
  names and paths instead of guessing.

**The dendritic pattern:**

- [mightyiam/dendritic](https://github.com/mightyiam/dendritic): the pattern's definition,
  and the source of the `flake.modules.<class>.<name>` plus `deferredModule` storage
  convention (*Module storage*).
- [The Dendritic Pattern with flake-parts (nix-book)](https://saylesss88.github.io/flakes/dendritic_flake_parts.html):
  a code-first walkthrough, wired the closest to this repo.
- [DeepWiki: Dendritic Pattern (vic/import-tree)](https://deepwiki.com/vic/import-tree/4.4-dendritic-pattern):
  the module-per-file rule and `deferredModule` value merging.
- [NixOS Discourse: the dendritic pattern](https://discourse.nixos.org/t/the-dendritic-pattern/61271):
  community discussion.
- [Dendrix](http://dendrix.oeiuwq.com/Dendritic.html): community dendritic configs, which
  can share `flake.modules` output with this one.

**Dev tools:** `direnv` with `nix-direnv`; per-project `perSystem` dev shells
(*Per-project toolchains*); `nixd` for the language server; `statix` and `deadnix` for
lint; `nixfmt` for formatting; `nvd`, `nix-diff` and `nix-tree` for inspection.

**Avoid:** `flake-utils` (replaced here by `flake-parts` and `import-tree`), manual import
wiring, and duplicated per-host config.

---

## Everyday commands

```bash
# Rebuild this machine (passwordless for my.user.name):
sudo nixos-rebuild switch --flake ~/nixos#nixos-scepter

# Bootstrap or re-bootstrap (regenerates hardware/<hostname>.nix if missing):
bash ~/nixos/nix-init.sh

# Apply only the dotfiles (Home Manager) on a non-NixOS machine:
home-manager switch --flake ~/nixos#<user>

# Before a commit. The `unknown flake output 'modules'` warning is expected;
# deadnix skips hardware/ because the scan half of that file is generated.
nix fmt && statix check ~/nixos && deadnix --exclude ~/nixos/hardware ~/nixos && nix flake check ~/nixos

# See what a rebuild would change (nvd is on the system PATH, base/nh.nix):
nixos-rebuild build --flake ~/nixos#nixos-scepter
nix store diff-closures /run/current-system ./result   # always available
nvd diff /run/current-system ./result                  # easier to read

# Dev shell (nixd, statix, deadnix, nvd):
nix develop

# Garbage collection. The weekly automatic GC (base/nix.nix) keeps every generation and
# frees only dead store paths. Pruning generations is a manual step:
sudo nix-collect-garbage --delete-older-than 30d   # drop generations older than 30 days
sudo nix-collect-garbage -d                        # drop ALL old generations (keep current)
nix-store --optimise                               # one-off dedupe of the existing store

# Update inputs, reviewed (Security Manager). The weekly `pull` timer is off on this host
# (my.security.manager.updates.autoPull = false), so all four run by hand:
security-manager pull      # candidate branch: flake update, build (no switch), scan, triage
security-manager status    # quarantine clocks and verdicts
security-manager report    # read the committed candidate review
security-manager apply     # merge gate: fresh rescan, merge, switch (the only accept)

# Update inputs, raw. SKIPS the Security Manager quarantine and review; emergencies only:
nix flake update --flake ~/nixos && sudo nixos-rebuild switch --flake ~/nixos#nixos-scepter

# Scan data before importing it (Security Manager ingest). Stage batches under
# /var/lib/security-manager/ingest, never in $HOME:
security-manager-ingest-signatures                      # refresh ClamAV signatures (needs network)
security-manager-ingest-sandbox <batch> <cmd> [args]    # run one scanner, read-only and offline

# Tailnet (network/tailscale.nix). One browser login per machine:
sudo tailscale up
tailscale status                  # peers and their 100.x addresses
tailscale lock status             # tailnet lock is on; a new node must be signed by a trusted node
systemctl --user status taildrop  # network/taildrop.nix: received files land in ~/inbox

# Mullvad (network/mullvad.nix):
mullvad account login
mullvad connect
mullvad status

# Proton VPN (network/proton.nix). Free and paid use the same app; log in in the window:
protonvpn-app

# Remote desktop (network/sunshine.nix):
systemctl --user status sunshine
journalctl --user -u sunshine -n 50 | grep -E 'Screencasting|Selected monitor|encoder'

# niri workspace layout (desktop/niri/workspace-layout/):
wslayout show             # the live layout as a tree (--json for the model both GUIs read)
wslayout capture <name>   # save the active workspace's arrangement (--all for every workspace)
wslayout restore <name>   # put it back (--plan previews as JSON; --dry-run prints actions)
wslayout desktop move 3 1 # reorder workspaces; labels renumber (also: lane move/order,
                          # window send/newlane). Moving a workspace to another display is
                          # done by drag, by menu, or with the plugin's moveDesktopTo over IPC.
wslayout gui              # System Settings at the Workspaces section (also: system-settings gui)

# Session across a reboot. The snapshot timer and the login restore are off on this host
# (my.desktop.niri.sessionRecovery.enable = false), so these are the manual path:
wslayout session save     # snapshot now (~/.local/state/wslayout/session.json)
wslayout session restore  # put it back now (--force: again, even if login already did)
wslayout undo             # reopen the last closed window (--list to see the stack)

# Re-measure mouse DPI when two mice stop feeling alike (input/mouse-dpi/). Rebuild and
# REPLUG after: hwdb is read when the device appears.
measure-mouse-dpi                            # ratio between mice; prints my.input.mouseDpi
measure-mouse-dpi --reference "MX Master"    # name the one whose speed you like
mouse-dpi-tool /dev/input/event12            # one mouse's absolute DPI (eDPI math)
```

---

The NixOS snowflake at the top is from the [NixOS project](https://github.com/NixOS/nixos-artwork/tree/master/logo),
by Simon Frankau and Tim Cuthbertson, used unchanged under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
The SCEPTER wordmark is set in Orbitron by Matt McInerney (The League of Moveable Type),
under the [SIL Open Font License 1.1](https://openfontlicense.org/), with the letters converted to outlines.
