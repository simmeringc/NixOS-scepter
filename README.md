# nixos configuration: architecture and paradigm

> **Read this first.** This file is the source of truth for *how* this NixOS
> configuration is structured and *why*. Any agent (Claude included) editing this
> repo should read this before touching modules, so changes stay aligned with the
> paradigm instead of fighting it. It also serves as this repo's Claude instructions:
> the global `~/.claude/CLAUDE.md` points here for project-specific rules.

---

## 1. TL;DR

- **One flake** is the single source of truth for every machine and user environment.
- **Dendritic pattern**: every `.nix` file (except `flake.nix`) is a `flake-parts`
  module, auto-imported by `import-tree`. There is no manual import wiring.
- **Feature/aspect-oriented**, not `nixos/` vs `home/`. A single feature file can
  configure the NixOS layer *and* the Home Manager layer for the same concern.
- **Structure and data are separated.** Features declare `options.my.*`; hosts are
  thin files that *flip options*. Reuse means "import the module, set the option,"
  never copy-paste between hosts.
- **Staged rollout.** The advanced layers (disko, secrets, LUKS/TPM, lanzaboote,
  impermanence) are stubbed and enabled **one at a time**, verifying boot between
  each. We do not turn everything on at once on a fresh install.

If you only remember one rule: **add behavior by writing a feature module that
declares an option, then enable that option in a host.** Don't inline machine-specific
config into shared modules.

---

## 2. This machine (current ground truth)

| Fact | Value |
|---|---|
| Hostname | `nixos` |
| Primary user | `simmeringc` (Conner Simmering) |
| CPU | AMD (`kvm-amd`, redistributable microcode) |
| GPU | NVIDIA RTX 5080 (Blackwell, drives display) + AMD iGPU (idle). `my.hardware.nvidia.enable` |
| Disks | 4. NixOS NVMe: `ext4` root, `vfat` `/boot`, **unencrypted**. Windows NVMe hidden. WD Blue → vault. T7 Shield |
| Boot | `systemd-boot` (UEFI), **no** LUKS/secure-boot yet |
| Profile | `workstation` (`my.profiles.workstation.enable`): desktop + GUI apps + full dev |
| Desktop | niri + Noctalia shell (greetd/tuigreet); Plasma 6 and GNOME selectable via `my.desktop.environment` |
| Power | `my.power.performance.enable` + `my.power.preventIdle.enable`: never auto-suspend, blank, or lock |
| Peripherals | Bluetooth + Logitech/Solaar (`my.hardware.bluetooth.enable`, `my.hardware.logitech.enable`); Calibrite Display Pro HL colorimeter driven by ArgyllCMS (`my.hardware.argyllcms.enable`, see `subsystems/color-management/`) |
| nixpkgs | `nixos-unstable` |
| `stateVersion` | `26.05`. **Never** bump casually; see `man configuration.nix` |
| Agent rebuild | passwordless `nixos-rebuild` for `simmeringc` is wired and must stay |

The dendritic migration off the original inline `configuration.nix` is complete and
preserved these defaults. The refactor was **structural**; behavior changes only when a
feature is added deliberately, as several have been since (virtualization, Syncthing, the
GUI apps, profiles/roles).

---

## 3. Why this paradigm

This config moved from a single inline `configuration.nix` to a modular flake because:

1. **Scale.** This flake will eventually manage multiple machines (Framework,
   System76, ThinkPads, test VMs, a gaming rig) from one repo.
2. **Reuse over duplication.** Hardware-agnostic features with per-host overrides
   beat copy-pasting blocks between machines.
3. **AI ergonomics.** Small, single-concern modules with clear feature boundaries
   mean an agent can make a precise, low-risk edit with minimal context and a low
   hallucination surface. This is a primary design goal, not an afterthought.
4. **Auditability and reproducibility.** Declarative storage (disko), declarative
   secrets (sops-nix), and `nix flake check` make the whole system reviewable.

The dendritic pattern is the mechanism that delivers all four: file-as-module plus an
options namespace yields composable, movable, reusable building blocks.

---

## 4. Target repository layout

**System, subsystem, module.** Three words with specific meanings here, used
consistently throughout this README and in the folder names:

- The **system** is the whole machine. One flake, one `nixosConfiguration`, everything
  this repo builds.
- A **subsystem** is one coherent piece of it, sitting inside the system alongside its
  peers: display color, window management, the security posture, storage. It owns a
  concern end to end. `subsystems/<name>/` holds its record — plans, results, evidence;
  `modules/features/` holds its code.
- A **module** is one area of functioning: a single `.nix` file declaring one concern
  (§6.2). It is the unit the dendritic pattern moves around, and the thing a host
  enables with an option.

**A subsystem is made of modules, usually more than one.** Window management spans 25
files under `modules/features/desktop/niri/`; security spans 14 across sops, hardening,
the Airlock suite, and the privacy indicator; storage spans two services; typography
and color management span two each.

**But a subsystem may be exactly one module**, when one module is all its
organizational obligation takes. The split is by concern, not by count: if a single file
discharges the whole job and nothing about the concern wants to separate further, one
file is the right size and it is still a subsystem. The inverse also holds — a subsystem
can have *no* modules yet, which is what `subsystems/adjutant/` is today: a plan with no
code under it.

The distinction that matters: **a module is a unit of implementation, a subsystem is a
unit of responsibility.** Modules get moved, split, and merged freely (§4, rules of the
tree). A subsystem changes name only when what the machine is responsible for changes.

```
~/nixos/
├── flake.nix                  # Thin entrypoint: inputs + flake-parts mkFlake + import-tree
├── flake.lock
├── nix-init.sh                # bootstrap: regen hardware scan, rebuild (keep)
├── README.md                  # this file (architecture, conventions, agent + Claude guide)
├── backlog/                   # candidate work: captured, deliberately not scheduled. Apps
│                              #   to consider, architecture questions, the macOS gap map.
│                              #   Nothing here is committed work; see §11.
├── subsystems/                # one folder per subsystem (§4 defines the word). Its record,
│   │                          #   not its code: the plans specify what the modules must do
│   │                          #   and the outputs are evidence about this machine.
│   │                          #   §11 has the annotated list.
│   └── <name>/                #   one directory per subsystem, deliberately not listed
│                              #   here: the directories are the list, §11 annotates each
├── .githooks/                 # pre-commit gitleaks gate (armed by dev/git.nix)
├── .sops.yaml                 # sops rules: the age PUBLIC key; private key never here
├── secrets/                   # sops-encrypted secrets, committed as ciphertext (safe by design; see security/sops.nix)
│   └── secrets.yaml           # restic repo password + the two B2 keys; edit with `sops secrets/secrets.yaml`
│
├── hardware/                  # per-host generated scans, OUTSIDE modules/ (import-tree skips it)
│   └── nixos.nix              # this machine's scan; do not edit by hand
│
├── modules/                   # the dendritic tree; every .nix here is auto-imported
│   ├── flake/                 # flake-level wiring (not feature config)
│   │   ├── dendritic.nix      # declares flake.modules.<class>.<name> (the storage option)
│   │   ├── systems.nix        # systems = [ "x86_64-linux" ]
│   │   ├── fmt.nix            # formatter = nixfmt
│   │   └── shells.nix         # perSystem devShells (nixd, statix, deadnix, nvd)
│   │
│   ├── features/              # the heart of the config: one concern per file
│   │   ├── profiles/          # my.profiles.* -> my.roles.* (the host knob)
│   │   ├── base/              # nix, boot, locale, networking, users, earlyoom, zram, fstrim
│   │   ├── home-manager/      # HM baseline (stateVersion, self-management)
│   │   ├── desktop/           # options, fonts, font-viewer, gtk, qt, mime, wallpaper/; per-DE:
│   │   │   ├── gnome/         #   GDM/GNOME session, dconf, background
│   │   │   ├── kde/           #   SDDM/Plasma session (plasma-manager)
│   │   │   └── niri/          #   niri + Noctalia shell; foldered plugins per §6.2 (see §11)
│   │   ├── input/             # peripheral tuning: remaps, mouse DPI, vendor config pages
│   │   ├── power/             # my.power.* policy (performance, idle)
│   │   ├── audio/             # pipewire + RNNoise denoised mic source
│   │   ├── printing/          # printing.nix
│   │   ├── dev/               # zed, git, lazygit, nix-ld, envfs; shell/ (zsh, ghostty, tools)
│   │   ├── browsers/          # firefox.nix + chrome.nix
│   │   ├── passwords/         # bitwarden.nix (current) + keepassxc.nix (migration target)
│   │   ├── comms/             # discord.nix + thunderbird.nix (mail + calendar)
│   │   ├── media/             # vlc, loupe, papers, calibre, yt-dlp
│   │   ├── notes/             # obsidian.nix
│   │   ├── weather/           # mousam.nix (Open-Meteo, same service as the bar's card)
│   │   ├── gaming/            # steam.nix (my.gaming.steam)
│   │   ├── gamedev/           # my.gamedev.enable: godot, aseprite, tiled, blender
│   │   ├── trading/           # my.trading.enable: jvm contract, broker apps, tradingview
│   │   ├── production/        # my.production.enable: video, audio, music, image, vector, stream
│   │   ├── ai/                # buzz, grok-bot, grok-build, claude/, voxtype/
│   │   ├── network/           # tailscale, mosh, syncthing, sunshine (remote desktop)
│   │   ├── services/          # self-hosted: immich, restic
│   │   ├── virtualization/    # libvirt.nix, podman.nix
│   │   ├── hardware/          # nvidia, bluetooth, logitech, argyllcms, ddcutil (my.hardware.*.enable)
│   │   ├── monitoring/        # btop, nvtop, lm-sensors, bandwhich, gdu, ram-alert, filelight
│   │   ├── security/          # sops + the Airlock suite (plans and outputs live in /security)
│   │   └── storage/           # the disks and what is on them; disko + impermanence planned
│   │       ├── file-manager/  #   the swappable slot: dolphin/ today, more beside it
│   │       └── disk-manager/  #   health, encryption, backups, restore (app + plugin + CLI)
│   │
│   └── hosts/                 # thin composers: one file per machine
│       ├── mkHost.nix         # flake.lib.mkHost: shared host wiring (HM, module imports)
│       ├── nixos.nix          # this machine: picks a profile, flips host my.* options
│       ├── home.nix           # flake.homeConfigurations.simmeringc: HM layer standalone (non-NixOS)
│       └── _template.nix.example  # copy to <hostname>.nix to add a host (inert .example)
│
└── (no manual imports anywhere; import-tree walks modules/)
```

**Rules of the tree:**

- A file's *location* is documentation, not wiring. `import-tree` imports the whole
  `modules/` directory regardless of nesting. Move files freely to reflect intent.
- **`flake.nix` and `default.nix` are entry points, not modules** (dendritic
  convention). So the per-host file is named `nixos.nix`, not `default.nix`; it *is* a
  module and must be auto-imported. Never name a real module `default.nix`.
- Each machine's hardware scan (`hardware/<hostname>.nix`) is generated by
  `nixos-generate-config` (see `nix-init.sh`). These live under **`hardware/`, outside
  `modules/`**, on purpose: they are raw NixOS modules (not flake-parts modules), so
  import-tree must not pick them up. `mkHost` imports the right one by relative path.
  They are the only legitimately machine-bound files, so never hand-edit or share one
  between hosts.

---

## 5. The dendritic mechanics

### 5.1 Every file is a flake-parts module

`flake.nix` does almost nothing except declare inputs and hand the `modules/` tree to
`import-tree`:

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
    # Staged inputs are NOT here yet: each is added (with inputs.nixpkgs.follows =
    # "nixpkgs") only when its build-order step lands (see §7, §8). Those are:
    # disko, nixos-anywhere, lanzaboote, impermanence. (sops-nix graduated to a
    # real input 2026-08-08; mcp-nixos needed no input, it ships from nixpkgs.)
  };

  outputs = inputs@{ flake-parts, import-tree, ... }:
    flake-parts.lib.mkFlake { inherit inputs; }
      (import-tree ./modules);
}
```

Each module under `modules/` is a `flake-parts` module; it can define
`flake.nixosConfigurations`, `perSystem` outputs, custom options, and so on. Because
they all merge, a feature can contribute to many places at once.

### 5.1a Module storage: `flake.modules.<class>.<name>`

This is the canonical dendritic mechanic. `modules/flake/dendritic.nix` declares one
option:

```nix
flake.modules = <lazyAttrsOf (lazyAttrsOf deferredModule)>;
#               class (nixos | homeManager | darwin) ... name (deferredModule)
```

Feature files store their config there: `flake.modules.nixos.<name>` for system
config, `flake.modules.homeManager.<name>` for user config. Because the leaves are
**`deferredModule`**, many files may contribute to the same name and they merge.
That is why the baseline files `base/{nix,boot,locale,networking,users}.nix` all write to a
single `flake.modules.nixos.base`. Five small files become one cohesive "base" aspect.
(Folder location is just documentation, §4: `base/generations.nix` sits beside them for
intent but writes its own `flake.modules.nixos.generations`, so it does not merge into
`base`.)

```nix
# modules/features/base/boot.nix
{ flake.modules.nixos.base = { boot.loader.systemd-boot.enable = true; }; }
# modules/features/base/locale.nix
{ flake.modules.nixos.base = { time.timeZone = "America/Denver"; }; }
# these two (and the other base baseline files) merge into one modules.nixos.base
```

A cross-cutting feature can write to `flake.modules.nixos.foo` *and*
`flake.modules.homeManager.foo` in the same file, co-locating the system and user
layers.

> Use `flake.modules.<class>.<name>`, **not** the older `flake.nixosModules.<name>`.
> The former merges by name and is the recognized dendritic form; the latter requires
> a unique key per file and does not merge.

### 5.2 Features declare options; hosts set them

A feature module owns its concern *and* exposes a knob in the `my.*` namespace:

```nix
# modules/features/desktop/gnome/gnome.nix  (illustrative)
{
  flake.modules.nixos.desktop = { config, lib, ... }:
    let cfg = config.my.desktop;
    in {
      # NixOS-layer option that any host can flip:
      options.my.desktop.environment = lib.mkOption {
        type = lib.types.enum [ "gnome" "plasma" "headless" ];
        default = "gnome";
        description = "Which desktop this host runs.";
      };

      config = lib.mkIf (cfg.environment == "gnome") {
        services.xserver.enable = true;
        services.displayManager.gdm.enable = true;
        services.desktopManager.gnome.enable = true;
      };
    };
}
```

```nix
# modules/hosts/nixos.nix  (thin: pick a profile, point at hardware, flip host facts)
{ config, ... }:
{
  flake.nixosConfigurations.nixos = config.flake.lib.mkHost {
    hostname = "nixos";
    hardware = ../../hardware/nixos.nix;
    modules = [
      {
        my.profiles.workstation.enable = true;  # desktop + GUI apps + full dev
        my.hardware.nvidia.enable      = true;  # host hardware (not implied by profile)
        my.desktop.environment         = "gnome";
      }
    ];
  };
}
```

The point: structure (features) is reusable; data (host choices) is a short
declaration. The host picks a profile and the `my.*` options decide what turns on. All
the wiring that is identical across machines lives in `mkHost` (§5.5), so a second host
is another ~10-line file. When this machine and a future Framework laptop both want
GNOME, they both set `my.profiles.workstation.enable = true`, with zero duplication.

### 5.3 Cross-layer features

When a concern spans system and user space (for example, a remote-desktop feature
needs a firewall rule *and* a Home Manager service), put both in the same feature
file: write `flake.modules.nixos.remote-desktop` *and*
`flake.modules.homeManager.remote-desktop` side by side. That co-location is the
dendritic advantage over a rigid `nixos/` vs `home/` split.

### 5.4 Home Manager integration

Home Manager runs as a **NixOS module** (integrated) for this desktop machine. It is the
simplest path and keeps one `nixos-rebuild` as the single activation command. User config
is authored as `flake.modules.homeManager.<name>` modules; `mkHost` (§5.5) wires them into
`home-manager.users.simmeringc.imports`.

The **same** homeManager modules are *also* exposed as a standalone output,
`flake.homeConfigurations.simmeringc` (`modules/hosts/home.nix`), so the dotfiles layer can
be applied on a machine that is **not** NixOS:

```bash
home-manager switch --flake ~/nixos#simmeringc
```

This reuses the identical modules; it is an additional flake output, not a fork, and it
changes nothing about how the `nixos` host builds. It manages only the user layer: system
things (drivers, services, system fonts) are NixOS-only and stay with the host OS. Only
`x86_64-linux` is wired today; add `aarch64-darwin` (and a `/Users/<user>` home directory)
when a Mac actually needs it.

Because Home Manager is integrated **on the host**, every HM module receives **`osConfig`**:
the full evaluated NixOS system config. That is how a user-level feature reads a system-level
decision (for example, gating a GUI app on `osConfig.my.roles.graphical`, §5.5). In the
**standalone** path there is no system config, so `home.nix` injects a stub `osConfig` (both
roles on) via `extraSpecialArgs`; set `graphical = false` there for a headless target.

The stub carries **only `my.roles`**, not the rest of the `my.*` namespace. So a Home Manager
module that reads any other system option through `osConfig` (for example
`osConfig.my.desktop.environment` or `osConfig.my.power.*`) must default it with `or`:
`osConfig.my.desktop.environment or "gnome"`. A bare access throws `attribute 'desktop'
missing` and breaks the `homeConfigurations` output, since the stub has no such attribute.
See the convention in §6 and the worked example in `desktop/gnome/gnome-dconf.nix`.

### 5.5 Profiles, roles, and hosts

A host should not flip fifteen feature toggles. Instead it picks a **profile**, and the
profile sets **roles** that features gate on.

- **Profiles** (`modules/features/profiles/profiles.nix`) are the host-facing knob:
  `my.profiles.workstation.enable` (desktop + GUI apps + full dev toolchain) and
  `my.profiles.server.enable` (CLI dev toolchain + networking, no GUI).
- **Roles** are derived from the profile: `my.roles.graphical` (set by `workstation`)
  and `my.roles.cli` (set by either profile).
- **Features gate on a role**, not on a profile name, so they stay decoupled from the
  profile set. A NixOS feature reads `config.my.roles.*`; a Home Manager feature reads
  `osConfig.my.roles.*`. Example: `pipewire.nix` is `lib.mkIf config.my.roles.graphical`;
  `discord.nix` is `lib.mkIf osConfig.my.roles.graphical`.

Host-specific hardware and services (NVIDIA, Tailscale, libvirt, ...) keep their own
`my.<area>.<name>.enable` toggles and are set per host, since a profile cannot know a
machine has an NVIDIA GPU. To add a finer per-feature toggle to a profile-driven feature
later, give it a `my.<area>.<name>.enable` option defaulting from its role and gate on
that instead of the role directly.

**`mkHost`** (`modules/hosts/mkHost.nix`) is the host builder. It declares the
`flake.lib.mkHost` helper that assembles a `nixosSystem`: it pulls in every nixos-class
module, integrates Home Manager, imports every homeManager-class module into the user,
and applies the shared defaults (`stateVersion`, the HM `backupFileExtension`, etc.). All
the cross-host boilerplate lives there once. It takes `{ hostname, hardware, system ?
"x86_64-linux", modules ? [ ] }`.

**Adding a host:**

1. `cp modules/hosts/_template.nix.example modules/hosts/<hostname>.nix` and edit it
   (set the hostname, pick a profile, flip host-specific toggles).
2. On the new machine, generate its hardware scan (or just run `bash ~/nixos/nix-init.sh`,
   which does this and rebuilds):
   `sudo nixos-generate-config --show-hardware-config > ~/nixos/hardware/<hostname>.nix`
3. `git add` the new files (the flake cannot see untracked files).
4. `sudo nixos-rebuild switch --flake ~/nixos#<hostname>`.

---

## 6. Conventions (follow these when editing)

- **Document as you go (required).** Every file and every non-obvious choice is
  commented in plain English. This is a hard rule, not a nicety. See §6.1.
- **No em dashes** in code, comments, or docs. Use periods, colons, commas, or
  parentheses instead (mirrors the global writing-style rule).
- **Store modules under `flake.modules.<class>.<name>`.** Use `flake.modules.nixos.*`
  and `flake.modules.homeManager.*` (deferredModule storage from §5.1a), never the
  bare `flake.nixosModules.*` / `flake.homeModules.*` outputs. Contribute to an
  existing `<name>` to merge into that aspect; pick a new `<name>` for a new aspect.
- **Entry points are not modules.** `flake.nix` and `default.nix` are entry points;
  every other `.nix` is a module. Never name a real module `default.nix`.
- **Options namespace is `my.*`.** All custom options live under `my.` (for example
  `my.desktop`, `my.dev`, `my.security`). Never invent a second namespace.
- **One concern per file.** If a file does two unrelated things, split it.
- **Organize folders by concern, named for what they hold.** Use `audio/`, `dev/`,
  `comms/`, `ai/`, not module-class names like `home/`. See §6.2 for the full layout
  rules.
- **Prefer a `programs.*` module over a bare package** when one exists, so config is
  declarative. Package-only is an acceptable starting scaffold. See §6.3.
- **Keep user software at the user level.** Install user apps as
  `flake.modules.homeManager.*` features; use a system-level `programs.*` (nixos class)
  only when it genuinely must be system-wide.
- **Manage KDE Plasma config with `plasma-manager`.** It is the `programs.plasma.*` module
  for KDE (the prefer-a-module rule above), wired into Home Manager in `mkHost.nix` and
  `home.nix`. It seeds defaults while leaving KDE's System Settings editable, so it does not
  trip the read-only-symlink caveat in §6.3. The GNOME counterpart is plain `dconf.settings`
  (`desktop/gnome/gnome-dconf.nix`). Both session modules gate on `my.desktop.environment`.
- **Default `osConfig` reads in Home Manager modules.** A homeManager module that reads a
  system option beyond `my.roles` must use an `or` default
  (`osConfig.my.desktop.environment or "gnome"`), or the standalone `homeConfigurations`
  output (§5.4) fails to evaluate. The stub `osConfig` there only defines `my.roles`.
- **Composition with `mkDefault` / `mkForce`.** Features set sane defaults with
  `lib.mkDefault`; hosts override with plain values; use `mkForce` only when you must
  and leave a comment saying why.
- **Hosts contain no `pkgs.*` package lists of substance.** A host declares features
  and host-specific facts (hostname, hardware vendor, disk). Packages belong to the
  relevant feature.
- **Keep the entry point (`flake.nix`) thin.** No business logic; it only hands
  `modules/` to import-tree.
- **Don't bump `system.stateVersion`.** It is `26.05` and pins state-format
  compatibility; changing it is a migration, not a cleanup.
- **Preserve the passwordless `nixos-rebuild` rule** for `simmeringc`; the agent
  workflow depends on it. It lives in the `base` config.
- **Pin and root the toolchain of every project we own.** A project that depends on a
  specific tool version gets its own rev-pinned `flake.nix`, a committed `flake.lock`, an
  `.envrc`, and a one-time `direnv allow`. Without that last step the pin is inert. See
  §6.5.
- **Format and lint before declaring done:** `nix fmt`, `statix check`, `deadnix`,
  and `nix flake check`. A dev shell provides these.
- **Scan for secrets before every commit (required).** This repo is public on GitHub and
  the Nix store is world-readable, so a committed secret is an exposed secret, and git
  history keeps it exposed even after a later removal. Before staging, review the diff
  (`git diff --cached`) for tokens, API keys, passwords, private keys, `.credentials.json`
  or keyring material, and anything in the §6.3 secrets bucket. A secret that genuinely
  must live in the config goes through the sops-nix layer (`security/sops.nix`: encrypted
  in `secrets/secrets.yaml`, decrypted to `/run/secrets` at activation), never as
  plaintext. When unsure, leave it out and ask.

### 6.1 Documentation and comments (required)

A config is only as maintainable as it is readable. Because modules are small and
edited by both humans and AI with little surrounding context, **the comments are the
context.** Treat them as part of the code, not decoration.

**Every module file must:**

1. **Open with a header comment** stating *what concern this file owns* and any
   non-obvious *why*. One to three lines for an ordinary module. A module with real
   landmines may run longer, but only for the whys that stop someone breaking it, and
   never as narrative. If it wants paragraphs, it wants a
   `subsystems/` record and a §11 entry.
   Look at the existing files for the house style:
   ```nix
   # Bootloader baseline: systemd-boot on UEFI.
   # (LUKS / TPM / lanzaboote are staged later. See README.md §7.)
   ```

2. **Document every option it declares.** An `lib.mkOption` always has a `description`
   string (it shows up in generated docs), and gets an inline comment if the *intent*
   isn't obvious from the description.

3. **Explain the "why", not the "what".** Don't restate what Nix plainly says
   (`# enable firefox` above `programs.firefox.enable = true` is noise). Do explain
   trade-offs, ordering constraints, upstream quirks, and anything surprising:
   ```nix
   services.pulseaudio.enable = false;  # PipeWire replaces it; both on = broken audio
   ```

4. **Comment host option selections when they aren't self-evident.** A bare
   `my.desktop.environment = "gnome";` is fine; anything with a reason gets the reason.

5. **Flag preserved behavior and landmines.** When a line exists to match the
   pre-migration system, mirror an upstream default, or must-not-be-removed, say so
   (for example the passwordless-sudo note in `base/users.nix`). These comments
   prevent an agent from "cleaning up" something load-bearing.

6. **Point to the readme for cross-cutting context.** Reference sections like
   `# see README.md §7` rather than re-explaining the staged rollout in each file.

7. **Keep history in git, not in comments.** No dates, no "landed 2026-08-08", no
   record of what was tried, removed, or came back. `git log` already has it, and a
   comment describing a past state is a comment that is already wrong. Describe the
   code as it is now. If the history matters, it belongs in that subsystem's record.

**Maintenance rule:** a comment that no longer matches the code is a **bug**; fix it
in the same edit that changes the code. Stale documentation is worse than none. When
you add a staged feature (disko/sops/etc.), document *why it's disabled* and *what
enabling it depends on*, right at the toggle.

**Keep this README and `subsystems/` in sync with the repo (required).** The README is the
source of truth; treat updating it as part of the change, not an afterthought. In the
**same commit** that changes the repo, update every place that now disagrees with reality:

- **Structural changes** (a new flake output, a new feature area or concern folder, a
  moved/renamed/deleted file, a new `my.*` option, a new convention, a new command) **must**
  be reflected in the affected sections: the §4 layout tree, the relevant §5 mechanics, §9
  commands, §11 deep-dive list, and any `subsystems/` record covering that area. The
  standalone `homeConfigurations` work (§5.4) is the worked example: it touched §4, §5.4, §9,
  and the architecture page, all in one pass.
- **The §4 tree is a tree, not a description.** A new file or folder adds a *line*: the
  path, and a label under 60 characters saying what it owns. Never append detail to an
  existing tree line. The detail belongs in that file's own header (rule 1 above), and
  duplicating it here is how this section grew to a single 9,000-character line. If a
  concern genuinely needs explaining at length, it gets a `subsystems/` record and a §11 entry.
- **No line in this README may exceed 120 characters** outside fenced code blocks.
  That cap is the backstop for every rule above it.
- **Smaller changes** still get a doc touch wherever they affect anything documented (an
  option name, a path, a command, a default).
- A README or `subsystems/` record that no longer matches the repo is a **bug**, the same as a
  stale comment. If a change genuinely affects nothing documented, that is fine; do not
  invent documentation, just keep what exists true.

The goal: a reader (or agent) can open any single file and understand what it does,
why it exists, and what they must not break, without reading the whole tree.

### 6.2 File and folder conventions

**The naming rules are global and live in `~/.claude/CLAUDE.md`** (source:
`modules/features/ai/claude/CLAUDE.md`), because they are not specific to this repo.
In short: lowercase kebab-case for everything; ISO `YYYY-MM-DD` dates leading the
filename (`subsystems/window-management/2026-08-15_niri-session-restore.md`); a date only on files that record a
moment, never on files meant to stay true. Read that file for the rule and its
exceptions. What follows is what this repo adds.

**A leading `_` marks a non-module living inside `modules/`.** import-tree skips
`_`-prefixed paths, which is the only reason `_claude-desktop-package.nix` (a
`callPackage` derivation, not a flake-parts module) does not break evaluation. Use it
for package derivations and templates. Everything else under `modules/` must be a
flake-parts module, and getting this wrong fails at eval with an unhelpful error.

The global exceptions all have instances here, so recognize them before "fixing" one:
the `.qml` files under `niri/` and `security/airlock/` are PascalCase because the QML
engine resolves a type from its filename; `mkHost.nix` is camelCase because it declares
`flake.lib.mkHost`; `SUMMARY.md` is written by name by Airlock, and `SKILL.md` is found
by name by Claude Code. Vendored content keeps upstream's naming
(`ai/claude/skills/prompt-master/`, `dev/shell/p10k.zsh`), as does the client report
spec in `skills/report-context/SKILL.md`, which is another organization's convention.

Dated files here are everything under `subsystems/`, plus the two dated lists in `backlog/`.
Everything else — every module, this README, `backlog/future-considerations.md` — is undated
because it is maintained rather than superseded. The two dated run directories are
`subsystems/security/outputs/<date>/` and `subsystems/color-management/measurements/<date>/`;
both follow the global rule (date-only name, `NN-` stage prefixes inside, `SUMMARY.md` as the
entry point). `base/generations.nix` emits the same ISO format into boot-menu labels.

Folder structure is documentation (import-tree ignores nesting), so make it say what
the code is.

- **Name folders by concern, not by module class.** `audio/`, `desktop/`, `dev/`,
  `comms/`, `ai/`. Do not create class-named buckets like `home/` or `nixos/`; the class
  lives in each file's `flake.modules.<class>` declaration, not in the path.
- **Keep the two baselines separate.** System baseline lives in `base/` (boot, locale,
  networking, nix, users, all merging into `modules.nixos.base`). The Home Manager
  baseline (state version, self-management) lives in `home-manager/`, not in `base/`.
- **Group a module with its data files in a folder, and put the module file inside it.**
  A feature that ships data (a CLAUDE.md, a theme, a script) gets a folder holding both,
  and the module references the data by relative path. Examples:
  `ai/claude/claude-code.nix` beside `ai/claude/CLAUDE.md` (`context = ./CLAUDE.md`),
  and `home-manager/home-manager.nix`. Name the module file for the folder or the tool,
  never `default.nix` (that is a reserved entry-point name, §4).
- **Single-concern files may be flat or foldered.** A lone module with no data files can
  sit as `concern/<tool>.nix`. Once it grows companion files, give it a folder.
- **One tool per file when the tools are independent; group only a genuine single concern.**
  A bare list of standalone tools that share no configuration gets one file each, named for
  the tool. The genre folders are the model (`browsers/`, `comms/`, `production/`: one
  independent tool per file), and `monitoring/` follows it (`btop.nix`, `nvtop.nix`,
  `lm-sensors.nix`, `bandwhich.nix`, one independent TUI apiece). The old catch-all
  `apps/` bucket is retired (2026-08-08): a new GUI app starts in the genre folder it
  belongs to (`browsers/`, `passwords/`, `comms/`, `media/`, `notes/`, ...), creating a
  new genre folder if none fits. Do not recreate a miscellaneous bucket. Group several
  tools into one file *only* when they form one
  cohesive concern: a **configured integration layer** where each entry is wired in, not just
  installed (`dev/shell/shell-tools.nix`, where every tool is a `programs.<x>.enable` that
  hooks into zsh), or a **feature whose parts are used together** (`niri/niri-screencapture.nix`'s
  grim+slurp+satty+tesseract capture stack; `niri/niri-clipboard.nix`'s cliphist + its
  wl-clipboard backend). The test: if you can drop one tool from the list without touching the
  rest, they are independent and belong in separate files; if removing one breaks or guts the
  others, they are one concern. A bare `home.packages = [ a b c ]` with no shared config is the
  smell that a file is a bucket, not a concern.

### 6.3 Application config: declarative vs app-managed

App config under `~` falls into three buckets. Only one belongs in Nix.

- **Authored config (declare it):** things you write and want reproducible, such as a
  package choice, a global `CLAUDE.md`, editor settings, keymaps, extensions. These go
  in a feature module.
- **App-maintained state (leave it):** files the app rewrites itself, such as session
  history, caches, and live preference toggles. Treat these like browser cache. They
  stay mutable and out of Nix.
- **Secrets (never in Nix):** tokens and credentials. The Nix store is world-readable,
  so a secret symlinked from it is exposed. Let the app write these at runtime, or, when
  the *config* consumes the secret (service credentials, not human logins or app-managed
  OAuth tokens), declare it through sops-nix (`security/sops.nix`, §7.4).

For a config file the app rewrites live (theme, model, window state):

- If the program's Home Manager module offers a **writable merge** (for example
  `programs.zed-editor` with `mutableUserSettings = true`, which deep-merges declared
  settings into the real file and leaves it writable), use it: you get declarative
  defaults *and* live in-app edits.
- If the module only writes a **read-only symlink** and the app rewrites that file (for
  example `programs.claude-code`'s `settings.json`), prefer to leave it app-managed.
  Owning it makes the file read-only and breaks the app's live writes. Declare only the
  parts the app does not rewrite (package, `CLAUDE.md`).

Worked example, `~/.claude`: declare the `claude-code` package and the global
`CLAUDE.md`, plus the `commands/`, `skills/` and `scripts/` dirs as out-of-store symlinks
(`modules/features/ai/claude/`); leave the user's `settings.json`, session state, history,
caches, and `.credentials.json` alone. What we fix declaratively (the statusline, the
policy bits `includeCoAuthoredBy = false` and `skipDangerousModePermissionPrompt = true`,
and the startup defaults `model = "opus[1m]"` and `permissions.defaultMode = "auto"`) goes
in Claude Code's system *managed-settings* policy file (`/etc/claude-code/managed-settings.json`
via `environment.etc`), not the user's `settings.json`: managed settings *merge* and override
only the keys they define, so those are pinned while theme and the other live preferences
stay app-managed. The pinned model sets what every new session starts as; `--model` on the
command line still outranks it (verified), so scripted overrides and subagent model choices
keep working, and changing the standing default is an edit here plus a rebuild. That is the general escape hatch for "declare the settings that should never drift
without owning the whole app-rewritten file": pin policy there, leave volatile preferences
app-managed.

**Convention: authored config we iterate on is an out-of-store symlink to the repo, so
edits are live.** For a declared file we edit often (the global `CLAUDE.md`), we link it
with Home Manager's `config.lib.file.mkOutOfStoreSymlink` so `~/.claude/CLAUDE.md` points
**straight at the working-tree file** in this repo. Editing the source in `~/nixos` takes
effect immediately, with no rebuild. The trade-off, accepted deliberately: the file's
*content* is no longer pinned in the Nix store closure; its reproducibility now rides on
**git** (the file is committed here) and on the repo being checked out at `~/nixos`. That is
acceptable because the entire flake is already backed up and reproduced via git in exactly
the same way, so this file is no less durable than the rest of the config; the only practical
caveat is a dangling symlink on a machine where the repo is absent. We use the store-copy
form (`context = ./CLAUDE.md`, pinned and self-contained but rebuild-to-change) only when a
file genuinely must survive without the repo present. (Files the app rewrites live are still
handled the other way above: a writable merge like `mutableUserSettings`, or app-managed.)

### 6.4 Display scaling: fix it at the compositor, never per app

DP-3 runs 3840x2160 at niri scale 1.5, and Wayland-native apps get that for free. X11 apps
go through xwayland-satellite (`desktop/niri/niri-xwayland.nix`), which is also the
**XSettings manager** for the X11 display: it publishes one global `Xft/DPI` that every X11
client reads, and it derives that from the **smallest** scale across all outputs. So every
output's scale is load-bearing, including outputs nobody can see. The vkms parking output
(`desktop/niri/config.kdl`) sat at the default 1.0 and thereby pinned every X11 app on the
machine to 1x while the real display ran 1.5x. Its scale is now pinned to match, and that
one line is the entire mechanism.

**Convention: no per-app scale environment variables.** `QT_SCALE_FACTOR`, `GDK_SCALE` and
friends do not merely become redundant once the output scales are right, they *multiply*
with them. Qt's xcb backend already honours the published `Xft/DPI`, so an explicit 1.5 on
a 1.5 display yields 2.25x. If an X11 app comes up the wrong size, the output scales are
wrong; fix those rather than papering over it in the app's wrapper. The OpenSnitch GUI
wrapper (`security/opensnitch.nix`) carried exactly such a workaround and it is gone.

Three tiers, in the order to reach for them:

- **GTK and Qt on X11.** Correct automatically from XSettings. Nothing to do.
- **Anything Wayland-capable.** Force the native backend instead of scaling XWayland at
  all. The Electron apps here pass `--ozone-platform=wayland` (`passwords/bitwarden.nix`,
  `trading/tradingview.nix`, `ai/`), which sidesteps this section entirely and renders
  sharper besides. `--ozone-platform=auto` is not enough; it has picked x11 every time it
  was tested here.
- **Toolkits that ignore XSettings.** Use the app's own setting and treat it as
  app-managed state (§6.3). Java/Swing reads only `GDK_SCALE`, and its X11 scale is
  **integer-only** (ask for 1.5 and you get 1), so the install4j trading apps
  (`trading/jvm.nix` and its three consumers) cannot reach 1.5 by any environment
  variable and want their in-app font size instead. Steam's CEF UI ignores XSettings,
  `Xft.dpi`, and every scaling variable Valve used to honour, including the widely cited
  `STEAM_FORCE_DESKTOPUI_SCALING`; its only knob is Settings > Accessibility > UI Scale.

Debugging: `dump_xsettings` (from the `xsettingsd` package) prints what X11 clients
actually see. `Xft/DPI 98304` is 96 DPI at 1x, `147456` is 144 DPI at 1.5x. The value is
computed live and reads 1x until the first X11 surface maps, then settles, so measure it
with a real X11 window open. To see satellite's own reasoning, run a second instance on a
spare display: `RUST_LOG=debug xwayland-satellite :12`.

---

### 6.5 Per-project toolchains: pin the flake, then root it with direnv

Everything this repo installs rides `nixos-unstable`, so a routine input bump (Airlock's
weekly pull, or a raw `nix flake update`) can move a tool underneath a project that is
mid-flight. That is fine for a browser and hostile for a build toolchain: Godot minor
releases shift scene formats, and a project opened once on the newer engine is migrated in
place. The system config is the wrong place to solve this, because pinning there would
freeze the whole machine to hold one project still.

**Convention: a project we own that depends on a specific tool version pins that version
itself, in its own repo.** Four pieces, all of them in the project, none in this repo:

- `flake.nix` with `inputs.nixpkgs.url` pinned to an explicit **rev**, not a branch. A
  branch pin (`github:NixOS/nixpkgs/nixos-unstable`) still moves on the next
  `nix flake update` and only looks like a pin.
- `flake.lock`, committed. The rev says what was asked for; the lock records the hash of
  what was actually resolved.
- `.envrc` containing `use flake`. direnv puts the pinned tool ahead of the system one on
  `PATH` inside the directory and restores it on the way out.
- `.direnv/` and `result*` in `.gitignore`; the built profile is regenerable and must not
  be committed.

A project flake stays standalone. A plain `devShells.${system}.default` naming the one
system we build on is correct there, and it deliberately does not pull in `flake-parts` or
`import-tree`. The `perSystem` idiom in §8 describes *this* repo, which is many modules
evaluated across a system list (`modules/flake/shells.nix`); a single-target project gains
nothing from that machinery and should not import it. Do not "fix" a project flake to match
this one.

**Then run `direnv allow` once in the directory. Until that happens the pin is inert.**
This is the part that is easy to skip and easy to misread. `flake.lock` is not a garbage
collection root. It *names* a store path, it does not *claim* one, and `nix-collect-garbage`
never reads it. Before the first allow, the only thing keeping the pinned tool alive is that
some system generation happens to reference the identical build, which stops being true the
moment the system moves ahead. `direnv allow` builds the devshell profile and registers it
as a real root, so the weekly GC (§9, generation-preserving, frees dead paths only) walks
past it and the project keeps working offline and after any system bump.

The allow writes to three places, none of which are hand-managed:

| Location | Holds | In the backup |
|---|---|---|
| `~/.local/share/direnv/allow/<hash>` | the trust decision, one file per `.envrc`, keyed by its absolute path | yes, via the nightly `home` job. The `**/.direnv` exclude does not match this path |
| `<project>/.direnv/` | the built profile and cached environment | no, excluded by `**/.direnv` (`services/restic.nix`) and gitignored |
| `/nix/var/nix/gcroots/auto/` | root-owned symlinks back into `.direnv/` | no, system state, re-registered on the next `cd` |

Consequences worth knowing. Trust is keyed by the absolute path of the `.envrc`, so moving
or renaming a project orphans both the trust record and the root; re-run `direnv allow` at
the new path. A restic restore onto the same paths does **not** need a re-allow: the trust
record is in the backup even though `.direnv/` deliberately is not, so the first `cd`
rebuilds the profile and re-registers the root by itself. A clone onto a fresh machine, or
to a second path on this one, does need it. Changing the pinned rev moves the root onto the
new build and leaves the old version collectable, which is correct (we protect the
toolchain in use, not every toolchain ever used) but means a version bump is also the
moment cheap rollback ends.

**Scope this to our own repos.** `direnv allow` grants a directory the right to execute its
`.envrc` on every `cd`, and `.envrc` is arbitrary shell controlled by whoever wrote the
repo. For a cloned third-party project, read the file before allowing it. Blanket-allowing
clones would hand every upstream author a shell on this machine, which is not a trade the
rest of the security layer would survive.

Worked example: `~/game_dev/dragonstar` pins the rev shipping Godot 4.7.1 and is rooted;
the system-wide Godot in `gamedev/godot.nix` stays on unstable for everything else.

---

## 7. Build order (staged; do not do these all at once)

Each step is verified (boot, `nixos-rebuild switch`, reboot where relevant) before the
next. Keep a USB installer handy from step 5 onward. Layers are scaffolded as
**disabled features** so they can be toggled on individually.

1. **Flake, Home Manager, and dendritic skeleton.** Reproduce today's behavior
   exactly, just modularized. Stakes are low here, so get the structure right.
2. **`mcp-nixos` wiring. LANDED 2026-08-08** (declared in
   `ai/claude/claude-code.nix` beside the fastmail server, package from the pinned
   nixpkgs): the NixOS/HM/nixpkgs option MCP server, so module edits stop
   hallucinating option names.
3. **Disko**, then a clean reinstall via **`nixos-anywhere`.** This both gives
   declarative partitioning and *proves* the config is truly reproducible.
4. **Secrets (`sops-nix`). LANDED 2026-08-08, deliberately ahead of step 3**, with a
   standalone age key instead of one derived from the SSH host key: the backup layer
   (restic, `subsystems/storage/2026-08-08_backup-encryption-plan.md`) needs credentials
   *before* the step 3 disk wipe, and the key guarding the backups must survive that
   reinstall (a host-key-derived key would not).
5. **LUKS and TPM**, then **lanzaboote** (secure boot). One at a time, *verifying boot
   between each*. Keep a USB rescue stick handy. This is the *root* disk only; the media
   vault's LUKS is a separate, non-boot concern with its own order
   (`subsystems/storage/2026-08-16_media-vault-plan.md`) and does not wait on this step.

   Since 2026-08-17 this step carries more than it did. The cloud backups are live, and the
   age key that unlocks their credentials sits in plaintext on this unencrypted root disk.
   Client-side AES-256 and delete-less keys are all real, and all of them rest on a drive
   that anyone holding can read. This is the largest remaining hole in the design.
6. **Impermanence, last.** Only once we actually know what needs persisting, learned
   the easy way rather than by losing data.

> Why this order: each layer depends on the previous one's persisted state or proven
> reproducibility. Doing them simultaneously on a two-day-old install is how people end
> up reinstalling.

---

## 8. Toolchain and inputs

**Core:** flakes, the NixOS module system, `flake-parts`, `import-tree` (vic), the
dendritic pattern, Home Manager (as a NixOS module), and `plasma-manager` (declarative
KDE Plasma config; inert unless a host selects the plasma desktop).

**Staged (not yet in `flake.nix`; added with `follows = "nixpkgs"` when its step lands,
features start disabled):**

| Concern | Tool | Enabled at step |
|---|---|---|
| Declarative disk | `disko` | 3 |
| Remote install | `nixos-anywhere` | 3 |
| Secure boot | `lanzaboote` | 5 |
| Ephemeral root | `impermanence` | 6 |

(Graduated 2026-08-08: `sops-nix`, landed ahead of step 3, see §7.4; `mcp-nixos`, see §7.2.)

**Dev UX:** `direnv` with `nix-direnv`; `perSystem` devShells per project (pinned and
GC-rooted per §6.5); LSP via `nixd`; lint via `statix` and `deadnix`; format via `nixfmt`;
inspect with `nvd`, `nix-diff`, and `nix-tree`.

**Avoid:** `flake-utils` (superseded here by `flake-parts` and `import-tree`); manual
import wiring; per-host config duplication.

---

## 9. Everyday commands

```bash
# Rebuild this machine (passwordless for simmeringc):
sudo nixos-rebuild switch --flake ~/nixos#nixos

# Bootstrap / re-bootstrap (regenerates hardware/<hostname>.nix if missing):
bash ~/nixos/nix-init.sh

# Join the tailnet (network/tailscale.nix). One interactive browser login per machine;
# the node identity then persists in /var/lib/tailscale across reboots and rebuilds:
sudo tailscale up
tailscale status                  # peers and their 100.x addresses

# Remote desktop (network/sunshine.nix). A user service in the graphical session, so this
# host must be awake and logged in. First-run pairing has three manual steps and one field
# that is mislabelled: subsystems/remote-desktop/pairing-runbook.md.
systemctl --user status sunshine  # is the host up
journalctl --user -u sunshine -n 50 | grep -E 'Screencasting|Selected monitor|encoder'

# Update inputs, the reviewed way (Airlock, security plan Part 2; a weekly user timer
# runs `pull` unattended, so normally only status/report/apply are manual):
airlock pull      # candidate branch: flake update + build (not switch) + scan + triage
airlock status    # quarantine clocks and verdicts
airlock report    # read the committed candidate review
airlock apply     # merge gate: fresh rescan, merge, switch (the only accept)

# Scan data before importing it (Airlock ingest, security plan Part 3, phases I0 + I2).
# The `airlock ingest` pipeline itself is not built; these are the pieces it will call.
# Stage batches under /var/lib/airlock/ingest, never in $HOME, so nothing indexes,
# thumbnails, syncs, or backs up a corpus before it is deliberately promoted:
airlock-ingest-signatures                      # refresh ClamAV signatures (needs network)
airlock-ingest-sandbox <batch> <cmd> [args]    # run one scanner: batch read-only at
                                               # /batch, no network, capped time+memory

# Observe and replay the niri workspace layout (desktop/niri/workspace-layout/).
# A window you open when you want it, not a bar widget; closing it ends the process:
wslayout show             # the live layout as a tree (--json for the model both GUIs read)
wslayout capture <name>   # save the active desktop's arrangement (--all for every desktop)
wslayout restore <name>   # put it back (--dry-run prints the niri actions and changes nothing)
wslayout gui              # the observer window (idempotent: raises an open one)

# The session carries itself across a reboot: a timer snapshots every desktop every two
# minutes and a login service puts it back, so both commands below are for when you want
# to force the issue. Mod+Shift+T reopens the last window closed, browser-tab style, off
# a stack the wslayout-track service keeps. What returns is every window on the right
# lane of the right desktop, in the right column, at the right size, from the command
# that made it, terminals in the directory they were in. What was INSIDE a window is the
# application's business: Wayland has no session protocol for a compositor to ask.
wslayout session save     # snapshot now (~/.local/state/wslayout/session.json, not the repo)
wslayout session restore  # put it back now (--force: again, even if login already did)
wslayout undo             # reopen the last closed window (--list to see the stack)

# Re-measure mouse DPI when two mice stop feeling alike, e.g. after a DPI button gets
# pressed (input/mouse-dpi/). Drag each mouse the same distance the same number of times,
# Ctrl-C, and it prints the my.input.mouseDpi entries to paste into the host. Polling rate
# is reported alongside as a diagnostic; it does not affect pointer speed. Rebuild and
# replug afterwards: hwdb is read when a device appears, so a plugged-in mouse keeps the
# old value. Verify with `udevadm info /dev/input/eventN | grep MOUSE_DPI`:
measure-mouse-dpi                            # slowest mouse becomes the reference
measure-mouse-dpi --reference "MX Master"    # or name the one whose speed you like
# A matching ratio does not confirm either absolute DPI. For the true number (eDPI math,
# and the only figure a game sees, since games bypass this normalization entirely):
mouse-dpi-tool /dev/input/event12            # move that mouse a measured inch when prompted

# Update inputs, the raw way. This BYPASSES the Airlock quarantine/review pipeline;
# reserve it for emergencies (see subsystems/security/plans/2026-08-08_os-update-security-plan.md):
nix flake update --flake ~/nixos && sudo nixos-rebuild switch --flake ~/nixos#nixos

# Apply only the dotfiles (Home Manager) on a non-NixOS machine (§5.4):
home-manager switch --flake ~/nixos#simmeringc

# Pre-commit hygiene (the `unknown flake output 'modules'` warning is expected and benign).
# deadnix excludes hardware/: those are generated, do-not-edit scans (§4) and
# nixos-generate-config emits an unused `pkgs` arg we are not allowed to remove by hand.
nix fmt && statix check ~/nixos && deadnix --exclude ~/nixos/hardware ~/nixos && nix flake check ~/nixos

# Inspect what a rebuild would change (nvd lives in the dev shell):
nixos-rebuild build --flake ~/nixos#nixos
nix store diff-closures /run/current-system ./result   # always available
nix develop -c nvd diff /run/current-system ./result   # prettier, needs dev shell

# Dev shell (nixd, statix, deadnix, nvd):
nix develop

# Garbage collection. A weekly automatic GC runs already (base/nix.nix), but it is
# generation-preserving: it frees dead store paths only and never deletes a bootable
# generation. Pruning old generations is always a deliberate manual act:
sudo nix-collect-garbage --delete-older-than 30d   # drop generations older than 30 days
sudo nix-collect-garbage -d                        # drop ALL old generations (keep current)
nix-store --optimise                               # one-off dedupe of the existing store
```

---

## 10. For the agent editing this repo

1. **Read this file**, then read the host file (`modules/hosts/nixos.nix`) to
   see what's enabled before changing a feature.
2. To add capability, **write or extend a feature module under
   `flake.modules.nixos.<name>` (or `homeManager`) that declares a `my.*` option**,
   then enable it in the host. Merge into an existing aspect name, or add a new one.
   Do not inline it into a shared base.
3. Keep modules single-concern and small; that is what makes your edits safe.
4. **Comment every file and every non-obvious line (§6.1).** A header on each module,
   a `description` on each option, "why" not "what" inline, and update any comment you
   make stale in the same edit. Undocumented code is an incomplete edit. But comments
   have a ceiling as well as a floor: no history, no dates, no narrative (§6.1 rule 7).
   Over-documenting is its own defect, and it is the one this repo has had.
5. Respect the staged build order in §7. Do not enable disko/sops/luks/lanzaboote/
   impermanence speculatively; each is a deliberate, verified step.
6. Verify with `nix flake check` and a `nixos-rebuild build` before claiming success;
   report failures with their output.
7. Never edit a host's `hardware/<host>.nix` scan by hand or bump `stateVersion`.
8. **Update this README and the affected `subsystems/` record in the same commit** whenever the change touches
   anything they describe, especially structural changes (§6.1). Stale docs are bugs.
9. **Scan the staged diff for secrets before committing (§6).** Never commit tokens, keys,
   passwords, or credentials: the store is world-readable and this repo is public.

---

## 11. Sources and references

### The subsystem record (`subsystems/`)

One folder per subsystem, in the sense §4 defines it: one coherent piece of this machine
owning a concern end to end. This directory is its *record*; the code is in
`modules/features/`. Top level, and not commentary: these are not
commentary on the config: the plans specify what the modules must do, the outputs and
measurements are evidence about this hardware, and both are read and written by tooling
rather than only by people.

A topic graduates here when the work outlives a single writeup — when it accumulates a
plan, then results, then evidence, and a reader needs the whole thread rather than one
page. Work not yet started is the other thing entirely, and lives in `backlog/`.

- `subsystems/security/` — the endpoint security posture, in four parts.
  - `plans/2026-08-08_endpoint-security-plan.md`: part 1, the endpoint posture (threat model, layers 1-6).
  - `plans/2026-08-08_os-update-security-plan.md`: part 2, the OS update lifecycle (Airlock).
  - `plans/2026-08-11_ingest-security-plan.md`: part 3, the data ingest door (I0 + I2 landed).
  - `plans/2026-08-16_app-sandboxing-plan.md`: part 4, application confinement, including the
    clipboard (planned; only S0's restic exclude has landed).
  - `outputs/<YYYY-MM-DD>/`: one directory per scan run. Contents are gitignored: findings
    carry corpus paths, and corpus paths are PII in a public repo. Each run's `SUMMARY.md`
    is path-free and is the only committed artifact.
  - `outputs/airlock/`: the update pipeline's own committed candidate reviews. Airlock
    reads and writes this path by name (`security/airlock/airlock.nix`).
- `subsystems/color-management/` — display color on the wide-gamut panel.
  - `2026-06-22_srgb-clamp-design.md`: the design doc. Theory, panel primaries, the
    compositor options, and the §8 gamut matrix derivation. Status lives in the results doc.
  - `2026-07-05_srgb-clamp-results.md`: the running log, appended to rather than rewritten.
    Built and verified at scanout (§1-§12), turned **off** 2026-08-12 because one fixed CTM
    cannot keep wide-gamut content (§13), restarted 2026-08-15 around the colorimeter and
    the MacBook deadline (§14). Read §13 then §14 for current truth.
  - `measurements/<YYYY-MM-DD>/<display>/`: one directory per session. Committed, unlike
    `subsystems/security/outputs/`: no paths, no PII, and unrepeatable once the reference
    machine is gone. Conventions in its README.
- `subsystems/window-management/` — the niri desktop, which is the largest feature area in
  `modules/` and the one that generates the most findings.
  - `2026-06-22_niri-layout-experiments.md`: tabbed columns and `layout {}` tuning.
  - `2026-08-10_niri-desktop-performance.md`: desktop-switch latency and idle CPU, with the deferred items.
  - `2026-08-13_gaming-keybind-isolation.md`: fullscreen-focus (binds, audio, dictation) and why gamescope was dropped.
  - `2026-08-14_niri-workspace-improvements.md`: making lanes deliberate: walk limits and Hyper+N (planned).
  - `2026-08-17_nvidia-primary-render-plan.md`: moving niri's rendering to the RTX 5080 without
    losing hard isolation; the measured PCIe copy tax, the vkms constraint, and the
    parking-output migration that unlocks NVENC. Planned, no code.
  - `2026-08-17_media-pip-across-workspaces.md`: the macOS PiP behaviour on niri: Firefox's
    and Chrome's picture-in-picture windows, opened floating by a window rule and kept on
    the focused lane by `desktop/niri/sticky-windows/`, because niri 26.04 has no sticky
    window. Built 2026-08-17 with the measurements folded in; needs a switch to activate.
- `subsystems/keybinds/` — every layer between a keypress and an action: xremap's grab,
  niri's binds, the read-only dictation listeners beside them, and the cheatsheet that
  renders it all.
  - `2026-08-18_keybind-stack.md`: the founding map, which no single module header holds.
    The chord namespace by modifier layer, the modmap-versus-watcher rule three dead
    trigger candidates paid for (a modmap trigger is only right when the key's native
    meaning has to die), what fullscreen changes, and the cheatsheet's comment-parsing
    trap. All live. Also why a chord the watcher never grabs still has to be SWALLOWED at
    the compositor: Caps holds a real Ctrl, so a loose matcher reads Hyper+Z as Ctrl+Z, and
    only niri can hide a key from every app while leaving the evdev tap beneath it intact.
- `subsystems/recovery/` — carrying a session across a reboot. Three layers, and this
  subsystem builds only the first: the **compositor** layer (which window on which lane),
  the **application** layer (tabs and buffers, which every app keeps itself), and the
  **work** layer (`claude --resume`, git, files). Split out of `window-management/` on
  2026-08-16 when the first real reboot showed it is its own concern. **The compositor
  layer restores the shape and not the contents**: the wslayout session snapshot is off
  (`my.desktop.niri.sessionRecovery.enable = false`), so no window comes back, but since
  2026-08-18 niri-desktops rebuilds the desktops and their lanes empty at every niri start,
  and Mod+Shift+T reopens the last closed window again (`my.desktop.niri.reopenClosed.enable`,
  the tracker split out of the snapshot gate). The other two layers are unaffected by any
  of that and always were.
  - `2026-08-15_niri-session-restore.md`: what was built and why, and the four traps found
    landing it. Superseded as a status page, still the reference for the traps.
  - `2026-08-16_session-recovery-plan.md`: what the first reboot proved, five verified
    defects, and the seven candidate improvements to pick from. Planned, no code. Read this
    one first for the compositor layer.
  - `2026-08-17_application-session-recovery.md`: the application layer, written after an
    incident that blamed the wrong one. Where Firefox keeps its session store and how to
    read it, the tab-versus-window undo stacks, and the `Mod+Shift+T` collision that now
    makes the plan's turn-it-back-on instructions wrong.
  - `2026-08-18_desktop-scaffold-restore.md`: **landed**, the compositor layer as it stands.
    Desktops and their lanes come back empty at every niri start, out of the niri-desktops
    plugin's own settings rather than a snapshot, with the scaffold exemption that stops
    empty lanes evaporating before they can be refilled. Unverified across a real restart.
- `subsystems/storage/` — where the data lives, how it is encrypted, and what copies exist.
  - `2026-08-08_backup-encryption-plan.md`: the two-tier design and the phase order.
    **Phases 0 and 1 landed 2026-08-17**; see §7. Amended twice on 2026-08-16 (Tier 2 went
    local-first, then restic became the only tool) and four times on 2026-08-17, all
    corrections rather than changes. Carries the measurements that decided it (an 11.1 GB
    mbox, an 88 GB home) and the properties the design rests on.
  - `2026-08-17_first-backup-log.md`: the day the backups started, and the four things that
    went wrong doing it. Read this before the next repository is created: it is where the
    B2 native-API incompatibility, the dollars-per-day cap that stops uploads dead, and the
    "never filter secrets with a regex" lesson are written down.
  - `2026-08-16_media-vault-plan.md`: the media vault, a LUKS + btrfs disk at `/vault` that
    makes Tier 2 local-first. Planned, no code, but no longer blocked on anything external.
    Carries the SMR rule (never a restic repo on that disk), why
    `fileSystems.<name>.encrypted` is the wrong option for it, and the never-prune rule for
    the `hdd1` repo.
  - `2026-08-16_storage-health-plan.md`: answering "is my data okay?" in one native place.
    **S0 to S3 all landed 2026-08-17, as the Disk Manager
    (`modules/features/storage/disk-manager/`), and not in the shape this plan
    specified.** Both sensors now exist (smartd here, btrfs scrub already in the vault
    module), and the surface is a fourth Quickshell application rather than an Airlock page
    — an override the plan records against its own argument, along with the answer to the
    polkit question it left open (no polkit; every action opens a terminal and asks).
    **Built, not switched, and S2 is not proven**: `disk-manager browse` exists but no file
    has been restored through it, which by this subsystem's own rule means there is not yet
    a restore path.
  - `2026-08-18_wd-blue-smart-baseline.md`: the vault drive's first SMART reading, taken
    to answer "does any power saving sacrifice this hardware?" Healthy, wear modest, APM
    absent, nothing here spins it down. Holds the baseline counters and the delta
    procedure for deciding whether a standby timer is ever needed.
- `subsystems/remote-desktop/` — driving this desktop from the MacBook, over the tailnet.
  - `2026-08-17_sunshine-design.md`: why Sunshine and not wayvnc, waypipe or X11 forwarding,
    the four module settings that each look trimmable and are not, and the evidence from
    this machine (encoders, capture path, render nodes). **Verified end to end 2026-08-18**
    on the DP-3 mirror interim; the DP-2 dedicated output waits on a dummy plug (§5
    amendments).
  - `pairing-runbook.md`: the first-run procedure and troubleshooting. Undated, like the
    capture runbook, because Sunshine's web UI has already renamed one field under it.
- `subsystems/display-management/` — the outputs: what panels exist, where they sit,
  what they show, and who else is watching them.
  - `2026-08-18_display-manager-design.md`: Display Manager, the fifth Quickshell
    application. Outputs, placement, srgb-clamp state, DDC brightness, and Sunshine
    stream monitoring in one window, over a `display-manager` CLI. Carries the
    boundary against Workspace Layout (outputs versus windows) and color-management
    (control versus measurement), and the DDC brightness-only rule. The day's
    TV-hotplug incident is D6's founding case: an unknown output appearing is `warn`.
- `subsystems/nixos-management/` — what this system is made of, and where it has been.
  - `2026-08-17_nixos-manager-plan.md`: NixOS Manager, the second homegrown application.
    Generations (all 333, cross-referenced against git so each row shows its commit
    subject), store and pruning, flake pins, and package lookup. **Built and verified
    2026-08-17**; no rollback or prune has been driven through it yet. Carries the Airlock
    boundary that defines it: Airlock owns change that has not happened, this owns state
    that already exists.
- `subsystems/boot/` — how this machine starts, and how the menu that starts it is read.
  - `2026-08-18_boot-menu-readability.md`: the generation menu on a 4K text console. Why
    the font is the firmware's and the console mode is the only lever, why `"auto"` is a
    no-op on exactly this fault, and why the entry count is free (generations share their
    kernel and initrd by store path, so the 40 newest are one 41 MiB pair on a 1022 MiB
    ESP). **Changed 2026-08-18, unverified**: mode 2 is OEM-defined and cannot be seen from
    a running system. Read §7 before rebooting — it is written to cost one reboot rather
    than a cycle of them, using the menu's own `r` key instead of a rebuild per guess.
- `subsystems/app-design/` — the house style for the desktop applications written here,
  one directory per stack.
  - `quickshell/style-guide.md`: undated, because it is maintained rather than superseded.
    Derived from Airlock and now binding on all four Quickshell applications (Airlock,
    NixOS Manager, Disk Manager, Workspace Layout): the CLI-is-the-brain rule, the token
    scale, the component vocabulary, health semantics, the collector cost budget, and the
    traps that produce no error message. Named for Quickshell and not for QML or Qt because
    about half of it — including three of the seven traps — is Quickshell's behavior rather
    than the language's, and looking those up in Qt's documentation finds nothing. The four
    applications share this document and deliberately share no code.
- `subsystems/adjutant/2026-08-13_adjutant-plan.md`: the Adjutant, a resident system AI
  (voice, face, mind). Planned, no code.
- `subsystems/typography/2026-08-15_font-improvements.md`: web UI font substitution, what
  shipped and what is left (partly done).

### The backlog (`backlog/`)

Candidate work: captured so it is not lost, deliberately **not** scheduled. Nothing here
is committed work, and an item sitting untouched for months is the expected outcome
rather than a missed deadline — which is why this is a backlog and not a to-do list. When
an item is picked up and grows a plan, it leaves for `subsystems/`.

- `2026-06-21_recommendations.md`: apps, tooling, and hardening to consider. Dated,
  because it is a snapshot of what looked worth doing that day; done items are struck
  through in place rather than deleted.
- `2026-08-13_macos-app-migration.md`: the macOS-to-Linux app and capability gap map,
  one section per application with a verdict, the Linux answer, and the wiring.
- `future-considerations.md`: architecture and organization questions to revisit.
  Undated, because it is maintained rather than superseded.

### The dendritic pattern (consulted when verifying this repo is to-spec)

- [mightyiam/dendritic](https://github.com/mightyiam/dendritic): the formal pattern
  definition. Source for the `flake.modules.<class>.<name>` plus `deferredModule`
  storage convention this repo follows (§5.1a).
- [The Dendritic Pattern with flake-parts (nix-book)](https://saylesss88.github.io/flakes/dendritic_flake_parts.html):
  a practical, code-first walkthrough; the closest match to how this repo is wired.
- [DeepWiki: Dendritic Pattern (vic/import-tree)](https://deepwiki.com/vic/import-tree/4.4-dendritic-pattern):
  explains the module-per-file rule and `deferredModule` value-merging.
- [NixOS Discourse: the dendritic pattern](https://discourse.nixos.org/t/the-dendritic-pattern/61271):
  community discussion and rationale.
- [Dendrix](http://dendrix.oeiuwq.com/Dendritic.html): community-driven dendritic
  configs (the ecosystem our `flake.modules` output is shareable with).

### Core tooling

- [flake-parts](https://flake.parts/) ([repo](https://github.com/hercules-ci/flake-parts)):
  the module system structuring our flake (`mkFlake`, `perSystem`, `flake.*`).
- [vic/import-tree](https://github.com/vic/import-tree): auto-imports every file
  under `modules/`; the `import-tree ./modules` in `flake.nix`.
- [Home Manager](https://github.com/nix-community/home-manager)
  ([manual](https://nix-community.github.io/home-manager/)): user environment,
  integrated as a NixOS module (§5.4).
- [NixOS options search](https://search.nixos.org/options) and
  [Home Manager options search](https://home-manager-options.extranix.com/): verify
  option names and paths instead of guessing (until `mcp-nixos` is wired, §7 step 2).

### Staged layers (links for when each step lands, §7)

- [mcp-nixos](https://github.com/utensils/mcp-nixos): AI option lookup (step 2)
- [disko](https://github.com/nix-community/disko): declarative partitioning (step 3)
- [nixos-anywhere](https://github.com/nix-community/nixos-anywhere): remote install (step 3)
- [sops-nix](https://github.com/Mic92/sops-nix): secrets (step 4)
- [lanzaboote](https://github.com/nix-community/lanzaboote): secure boot (step 5)
- [impermanence](https://github.com/nix-community/impermanence): ephemeral root (step 6)
