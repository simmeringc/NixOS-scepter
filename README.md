# NixOS configuration: paradigm and architecture

> **Parked 2026-09-02.** The daily driver moved back to the Mac; this machine is kept,
> not wiped. The handoff notes say where everything is and how to resume.
>
> **Read this first.** This file is the source of truth for *how* this NixOS
> configuration is structured and *why*. It assumes no Nix knowledge. Any agent (Claude
> included) editing this repo should read it before touching modules, so changes stay
> aligned with the paradigm instead of fighting it. It also serves as this repo's Claude
> instructions: the global `~/.claude/CLAUDE.md` points here for project-specific rules.
>
> **How to read it.** Straight through, once. *How the system works* and *Why this
> paradigm* are what this repo is and why it is shaped that way. *Repository layout* is
> where everything lives. The rest is mechanics, conventions, and operations. The two to
> come back to are the layout tree and *Conventions*.

---

## How the system works

NixOS builds the whole machine from text files: which programs are installed, which
services run, the kernel, and the settings inside each app. You edit a file, run one
rebuild command, and the machine matches the file. Nothing is installed or configured by
hand. Two things follow, and they are the point: a wiped machine can be rebuilt into
exactly this one, and nothing on it changes until you change it. The only question left is
how to organize the files, and these five rules are this repo's answer.

- **One flake is the single source of truth.** A *flake* is the file Nix starts from. It
  names every ingredient at an exact version and produces the finished machine. This repo
  has one, covering every machine and user environment, so two machines cannot drift apart
  by accident.
  *In Nix terms:* one `flake.nix`, with a `flake.lock` pinning every input revision.

- **Dendritic pattern: the file tree is the wiring.** Saving a new `.nix` file under
  `modules/` puts it in the build. There is no index or import list to update, so a file
  cannot be left out by mistake.
  *In Nix terms:* every `.nix` file (except `flake.nix`) is a `flake-parts` module,
  auto-imported by `import-tree`. There is no manual import wiring.

- **Grouped by feature, not by layer.** One file owns one subject and does everything that
  subject needs. `features/network/syncthing.nix` opens the machine's firewall ports and
  runs the sync daemon as the user, in one file, off one switch. It does not split into a
  system folder and a dotfiles folder.
  *In Nix terms:* feature/aspect-oriented, not `nixos/` vs `home/`. A single feature file
  can configure the NixOS layer *and* the Home Manager layer for the same concern.

- **Features offer switches; hosts flip them.** A feature file holds the real work and
  exposes one switch. A machine's file only picks switches: one line,
  `my.gaming.steam.enable = true;` in `modules/hosts/nixos-scepter.nix`, is the whole of
  installing Steam here, and it is the same line again on the next machine.
  *In Nix terms:* features declare `options.my.*`; hosts are thin files that *flip
  options*. Reuse means "import the module, set the option," never copy-paste between hosts.

- **Staged rollout.** The layers that can stop a machine booting are written switched off,
  then turned on one at a time, rebooting in between. When boot breaks, only one thing had
  changed.
  *In Nix terms:* an advanced layer ships as a disabled feature and is enabled on its own,
  verifying boot, never all at once on a fresh install; the record of doing it is
  `backlog/2026-08-19_staged-rollout.md`.

If you only remember one rule: **add behavior by writing a feature module that
declares an option, then enable that option in a host.** Don't inline machine-specific
config into shared modules.

---

## Why this paradigm

The first two reasons are why the machine is run this way at all. The rest are why the
config is split into modules instead of one inline `configuration.nix`.

1. **Rebuild a whole machine from this repo.** This is the reason it exists. The repo is
   the machine: the programs, the services, and the settings inside those programs. On a
   blank disk, install NixOS, clone this repo, run one command, and the machine comes back
   as it was, instead of a week of reinstalling and clicking through settings.
   *In this repo:* `nix-init.sh` regenerates the hardware scan and rebuilds. Home Manager
   is the same idea applied to a user's home directory, so app settings come back too, as
   long as they are written down here: editor config, keymaps, shell setup, extensions.
   What does not come back is what nobody wrote down. Files an app rewrites on its own
   (history, caches, a theme clicked in a GUI) stay mutable and out of Nix, and secrets are
   decrypted at runtime by sops, using a private key kept out of the repo (*Application
   config: declarative vs app-managed* is the full split).

2. **Nothing changes until you change it.** Every input is pinned to an exact revision, so
   the same repo builds the same system tomorrow and next year. No package moves under you,
   and no update arrives because some other program wanted it. Upgrading is a deliberate
   act you run, review, and can undo: each rebuild leaves the previous system in the boot
   menu.
   *In this repo:* `flake.lock` holds the pinned revisions, input updates go through the
   Security Manager quarantine and review, and the automatic GC is generation-preserving so
   the rollback entries survive (*Everyday commands*).

3. **Scale.** It started as one big file describing one machine. This repo is meant to
   manage every machine and user environment, so no file in it may assume there is only
   one host.
   *In this repo:* features are written host-agnostic, and the machine's own facts live in
   `modules/hosts/`.

4. **Reuse over duplication.** A feature wanted on two machines is written once, and the
   machines set the parts they need differently. Pasting it twice means fixing every
   future bug in it twice.
   *In this repo:* hardware-agnostic features with per-host overrides, not copy-pasted
   blocks between machines.

5. **AI ergonomics.** An agent makes a good edit when the file it needs is small and
   covers one subject, and a bad one when the answer is scattered across a system it must
   read in full first. This is a primary design goal, not an afterthought.
   *In this repo:* small, single-concern modules with clear feature boundaries mean a
   precise, low-risk edit from minimal context, with a low hallucination surface.

6. **Auditability.** One command checks the whole configuration before anything is built or
   installed, so a mistake surfaces in review rather than at the next boot.
   *In this repo:* `nix flake check`. Declarative secrets (sops-nix, 2026-08-08) and
   declarative storage (disko, 2026-09-03) have both landed
   (`backlog/2026-08-19_staged-rollout.md`).

The dendritic pattern is what delivers the last four. Because every file is a module and
every module exposes options, a file can be moved, reused on another machine, or switched
off without rewiring anything around it.

---

## Repository layout

**System, subsystem, module.** Three words with specific meanings here, used
consistently throughout this README and in the folder names:

- The **system** is the whole machine. One flake, one `nixosConfiguration`, everything
  this repo builds.
- A **subsystem** is one coherent piece of it, owning a concern end to end: display color,
  window management, the security posture, storage. `subsystems/<name>/` holds its
  **record**, `modules/features/` holds its **code**. *The record* defines this properly; the tree
  below lists every one.
- A **module** is one area of functioning: a single `.nix` file declaring one concern
  (*File and folder conventions*). It is the unit the dendritic pattern moves around, and the thing a host
  enables with an option.

```
~/nixos/
├── flake.nix                     # thin entrypoint: inputs + flake-parts mkFlake + import-tree
├── flake.lock                    # the resolved revision of every input
├── nix-init.sh                   # bootstrap: regenerate the hardware scan, then rebuild
├── README.md                     # this file
├── .githooks/                    # pre-commit gitleaks gate, armed by dev/git.nix
├── .sops.yaml                    # sops rules: the age PUBLIC key. The private key is never here
├── secrets/                      # sops-encrypted, committed as ciphertext (safe by design)
│   └── secrets.yaml              # restic password, the two B2 keys, the vault's LUKS keyfile; edit with `sops`
├── hardware/                     # per-host hardware facts + disko disk layout, OUTSIDE modules/ so import-tree skips them
│   └── nixos.nix                 # this machine: the generated scan + the authored disko layout; never shared between hosts
├── modules/                      # the dendritic tree: every .nix here is auto-imported, no manual wiring
│   ├── flake/                    # flake-level wiring, not feature config
│   │   ├── dendritic.nix         # declares flake.modules.<class>.<name>, the storage option
│   │   ├── systems.nix           # systems = [ "x86_64-linux" ]
│   │   ├── fmt.nix               # formatter = nixfmt
│   │   └── shells.nix            # perSystem devShells: nixd, statix, deadnix, nvd
│   ├── features/                 # one concern per file, in folders named for the concern
│   │   ├── ai/                   # grok; claude/ and voxtype/ carry their own data files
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
│   │   ├── passwords/            # bitwarden (current) + keepassxc (migration target)
│   │   ├── power/                # my.power.* policy: performance, idle, per-device savers
│   │   ├── printing/             # printing
│   │   ├── production/           # my.production.enable: video, audio, music, image, vector, stream
│   │   ├── profiles/             # my.profiles.* -> my.roles.*, the host-facing knob
│   │   ├── security/             # sops, auditd, usbguard, opensnitch; security-manager/ suite; confinement/ door; key-rotation/
│   │   ├── services/             # self-hosted: immich, restic, media-vault
│   │   ├── storage/              # the disks and what is on them; both surfaces are foldered
│   │   ├── trading/              # my.trading.enable: the jvm contract, broker apps, tradingview
│   │   ├── virtualization/       # libvirt + podman
│   │   └── weather/              # mousam (Open-Meteo, the same service the bar's card reads)
│   └── hosts/                    # thin composers: one file per machine
│       ├── mkHost.nix            # flake.lib.mkHost: the shared host wiring
│       ├── nixos.nix             # this machine: picks a profile, flips host my.* options
│       ├── home.nix              # flake.homeConfigurations.simmeringc, the standalone door
│       └── _template.nix.example # copy to <hostname>.nix to add a host (inert .example)
├── subsystems/                   # the record of each one: plans, results, evidence
│   ├── adjutant/                 # a resident system AI: voice, face, and the mind behind them
│   ├── app-design/               # the house style for the applications written here, one dir per stack
│   ├── audio/                    # the signal path both ways: the mic chain, its gain, and the playback baseline
│   ├── browsers/                 # which browser is default, and which settings Nix can and cannot own
│   ├── color-management/         # display colour on the wide-gamut panel: clamp, matrices, evidence
│   ├── communications/           # mail, calendars, contacts: one declared client for every identity
│   ├── cursors/                  # the pointer: which theme draws it, and why it is declared at all
│   ├── desktop-shell/            # the bar, launcher, notifications and lock screen: which shell draws them
│   ├── device-management/        # the session peripherals: displays, sound, mic, bluetooth, streams
│   ├── documentation-maintenance/ # how the repo's prose is kept true: what drifted, and the fixes
│   ├── file-management/          # the file manager and the sidebar that gets you around it
│   ├── keybinds/                 # every layer between a keypress and an action, and the cheatsheet
│   ├── memory-management/        # what this box does when RAM runs out: the tiers, the tuning, the evidence
│   ├── monitoring/               # the tools that say what this machine is doing, what they cost, what they miss
│   ├── network/                  # tailnet plus commercial VPNs: exposure, rejoin, tailcat, VPN rules
│   ├── nixos-operations/         # how Nix works, what this system is made of, and the app that shows it
│   ├── notifications/            # one funnel for every user-facing event on this desktop
│   ├── portability/              # rebuilding from bare metal, what leaving Nix would cost, macOS parity
│   ├── power/                    # walking away and going down: idle, lock, suspend, shutdown
│   ├── recovery/                 # carrying a session across a reboot, in three layers
│   ├── remote-desktop/           # driving this desktop from another machine, over the tailnet
│   ├── security/                 # endpoint posture: plans/ (incl. the register), protocols, outputs, containment/, logging/, key-rotation/, boot/ (the signed, TPM-unlocked chain)
│   ├── storage/                  # where the data lives, how it is encrypted, what copies exist
│   ├── system-settings/          # every settings and monitoring surface behind one window, one gear, one key
│   ├── terminal/                 # the emulator, the multiplexer, the shell, and what survives a reboot
│   ├── typography/               # what text this machine has and how it renders, the boot console included
│   ├── virtualization/           # the operating systems this machine hosts as guests, per OS and version
│   ├── weather/                  # what this machine knows about the sky, without asking where it is
│   ├── window-capture/           # screenshots, recording, and the overlay question behind them
│   └── window-management/        # the niri desktop in three parts: workspaces, rendering, window behavior
└── backlog/                      # candidate work: captured, deliberately not scheduled
    ├── 2026-06-21_recommendations.md          # apps, tooling and hardening to consider; done items struck out
    ├── 2026-07-05_future-considerations.md    # architecture and organization questions worth revisiting
    ├── 2026-08-13_macos-app-migration.md      # the macOS-to-Linux application and capability gap map
    ├── 2026-08-19_staged-rollout.md           # the advanced layers, the order they land in, and why that order
    ├── 2026-08-26_job-watcher-app.md          # a manager for the periodic timers nothing currently watches
    ├── 2026-08-26_mac-camera-as-webcam.md     # the client's camera as a local V4L2 device, since this machine has none
    ├── 2026-08-28_macos-pointer.md            # a macOS-like pointer: theme candidates, and the size ladder in the way
    ├── 2026-08-29_nixpak-audit.md             # understand the sandbox engine, then audit the code paths we run
    └── 2026-09-04_impermanence.md             # an ephemeral root: what it would take, and why a traditional desktop said no
```

**Rules of the tree:**

- A file's *location* is documentation, not wiring. `import-tree` imports the whole
  `modules/` directory regardless of nesting. Move files freely to reflect intent.
- **`flake.nix` and `default.nix` are entry points, not modules** (dendritic convention).
  So the per-host file is named `nixos.nix`, not `default.nix`; it *is* a module and must be
  auto-imported. Never name a real module `default.nix`.
- Each machine's hardware file (`hardware/<hostname>.nix`) holds the machine-bound facts
  from `nixos-generate-config --show-hardware-config` (kernel modules, CPU) and, since
  2026-09-03, the root disk's disko layout, which replaces the generated by-uuid
  filesystem scan (`subsystems/portability/2026-09-03_root-reinstall.md`). These live
  **outside `modules/`** on purpose: they are raw NixOS modules, not flake-parts modules,
  so import-tree must not pick them up. `mkHost` imports the right one by relative path.
  They are the only legitimately machine-bound files, so never share one between hosts.

**The tree above is the index, and it is checked.** Every directory under
`modules/features/`, every subsystem and every backlog file has a line, and a new one lands
in the same commit as its line. That is what makes an exhaustive list safe to keep: it is
verified rather than promised, and it drifted precisely while it was not. Rows sort the way
`LC_ALL=C ls` sorts. All three must print nothing:

```sh
cd ~/nixos
diff <(LC_ALL=C ls -d modules/features/*/ | xargs -n1 basename) \
     <(awk '/^│   ├── features\//,/^│   └── hosts\//' README.md | sed -n 's|^│   │   [├└]── \([a-z-]*\)/ .*|\1|p')

diff <(LC_ALL=C ls -d subsystems/*/ | xargs -n1 basename) \
     <(awk '/^├── subsystems\//,/^└── backlog\//' README.md | sed -n 's|^│   [├└]── \([a-z-]*\)/ .*|\1|p')

diff <(LC_ALL=C ls backlog/*.md | xargs -n1 basename) \
     <(awk '/^└── backlog\//,0' README.md | sed -n 's|^    [├└]── \([a-z0-9_-]*\.md\) .*|\1|p')
```

Output means an entry with no line, or a line whose directory was renamed or removed. Fix
the tree, not the check. **The pre-commit hook runs all three**, plus the no-section-citation
greps, the dated-names check on the record directories, this file's line cap, and a check
that no `.claude/` directory exists anywhere in the tree (the Claude harness lives at
`~/.claude` only; a stray one here means a session was launched inside the repo), so a
commit that breaks an invariant refuses instead of landing (`.githooks/pre-commit`).

### The record: `subsystems/` and `backlog/`

The tree above lists every directory under both. This is what they are for, and it is the
reason two of them sit in a repository of Nix modules at all.

**What a subsystem is.**

A **subsystem** is one coherent piece of this machine, sitting inside the system alongside
its peers and owning a concern end to end. `subsystems/<name>/` holds its **record** — the
plans that specify what its modules must do, the results of building them, and the evidence
gathered from this hardware. `modules/features/` holds its **code**.

**A subsystem is made of modules, usually more than one.** Window management spans dozens of
files under `modules/features/desktop/niri/`; security spans sops, hardening, the Security Manager
suite and the privacy indicator. Counts are deliberately not given here: they were, and they
went stale within days.

**But a subsystem may be exactly one module**, when one module is all its organizational
obligation takes. The split is by concern, not by count: if a single file discharges the
whole job and nothing about the concern wants to separate further, one file is the right
size and it is still a subsystem. The inverse also holds — a subsystem can have *no* modules
yet, which is what `adjutant/` is today: a plan with no code under it.

The distinction that matters: **a module is a unit of implementation, a subsystem is a unit
of responsibility.** Modules get moved, split and merged freely (see the rules of the tree above). A
subsystem changes name only when what the machine is responsible for changes, which is why
renaming a directory here is a larger act than moving a `.nix` file.

**Work that has not started is not a subsystem.** It has no modules to be responsible for
and nothing to record yet, so it lives in `backlog/` until it does.

**Where each piece of writing goes.**

There are three homes for writing *about* this repo and this machine, and every such piece
belongs to one of them. Prose that is itself configuration — the global `CLAUDE.md`, the
`SKILL.md` files — is none of these: it lives beside the module that installs it, because it
is data the repo ships rather than documentation of the repo.

- **`README.md`** — how the repo itself works. Maintained, undated, the source of truth.
  This file.
- **`subsystems/<name>/`** — the record of one subsystem: the plans that specify what its
  modules must do, the results of building them, and the evidence gathered from this
  hardware. These are not commentary, and some are not even prose: a breach sweep leaves
  its raw stages (local, gitignored) under `subsystems/security/outputs/<date>/` beside a
  hand-written `SUMMARY.md`, the one file of the run that is committed.
- **`backlog/`** — work not started. Captured so it is not lost, deliberately not
  scheduled, and an item sitting untouched for months is the expected outcome rather than a
  missed deadline. An item that gets picked up and grows a plan *moves* to `subsystems/`; it
  is never copied, because two documents describing one effort will disagree about what has
  been done.

The test: **does the work outlive a single writeup?** Plan, then results, then evidence,
with a reader needing the whole thread — `subsystems/`. Not begun — `backlog/`. Explains
the repo rather than the machine — here.

**Status appears in no index, here or in the layout tree.** Every document opens with its
own status block and that block is the only copy. A status repeated in an index is a status
that goes stale while the document it describes stays correct. An annotated roster with
per-document statuses lived in this section once and failed exactly that way, drifting
behind the records it described while two subsystems went unlisted entirely.

---

## The dendritic mechanics

*Repository layout* said a file's location is documentation rather than wiring. This
section is why that is true, and it is the part to understand before editing anything.

A *module* is one `.nix` file describing one concern. Nix reads every module, merges them
all into a single description of the machine, and builds that. Three rules do the rest:
every file is a module, modules that share a name merge into one, and features expose
options that hosts flip. Get this and the conventions that follow are obvious. Skip it and
they look arbitrary.

### Every file is a flake-parts module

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
    # The other inputs, each with inputs.nixpkgs.follows = "nixpkgs": sops-nix (secrets),
    # nixpak (application confinement), disko (the disk layout), lanzaboote (Secure Boot).
    # The real file says above each one why it is here.
  };

  outputs = inputs@{ flake-parts, import-tree, ... }:
    flake-parts.lib.mkFlake { inherit inputs; }
      (import-tree ./modules);
}
```

Two libraries do the work. `flake-parts` lets many small files each contribute a piece of
the flake's output, instead of one file having to produce all of it. `import-tree` hands it
every `.nix` file under `modules/`, recursively, so no file has to be listed anywhere.

Each module under `modules/` is a `flake-parts` module; it can define
`flake.nixosConfigurations`, `perSystem` outputs, custom options, and so on. Because
they all merge, a feature can contribute to many places at once.

### Module storage: `flake.modules.<class>.<name>`

This is the canonical dendritic mechanic. `modules/flake/dendritic.nix` declares one
option:

```nix
flake.modules = <lazyAttrsOf (lazyAttrsOf deferredModule)>;
#               class (nixos | homeManager | darwin) ... name (deferredModule)
```

Read that as a two-level shelf. The *class* is which layer the config belongs to: `nixos`
for the machine, `homeManager` for the user's home directory. The *name* is the aspect it
belongs to, and it is a label chosen by whoever writes the file.

Feature files store their config there: `flake.modules.nixos.<name>` for system
config, `flake.modules.homeManager.<name>` for user config. Because the leaves are
**`deferredModule`**, many files may write to the same name and Nix merges them into one
module, rather than the last file read winning.
That is why the baseline files `base/{nix,boot,locale,networking,users}.nix` all write to a
single `flake.modules.nixos.base`. Five small files become one cohesive "base" aspect.
(Folder location is just documentation: `base/generations.nix` sits beside them for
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

### Features declare options; hosts set them

An *option* is a named setting a module declares, with a type, a default, and a
description. Any other file may then set it. This repo keeps its own options under `my.*`
so they are never confused with the thousands NixOS itself defines. A feature module owns
its concern *and* exposes a knob in that namespace:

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
        my.profiles.workstation.enable = true;  # desktop + GUI apps + full dev
        my.hardware.nvidia.enable      = true;  # host hardware (not implied by profile)
        my.desktop.environment         = "niri";
      }
    ];
  };
}
```

The point: structure (features) is reusable; data (host choices) is a short
declaration. The host picks a profile and the `my.*` options decide what turns on. All
the wiring that is identical across machines lives in `mkHost` (see *Profiles, roles, and
hosts*), so a second host is another ~10-line file. When this machine and a future
Framework laptop both want the niri desktop, they both set
`my.profiles.workstation.enable = true`, with zero duplication.

### Cross-layer features

When a concern spans system and user space, put both halves in the same feature file:
write `flake.modules.nixos.<name>` *and* `flake.modules.homeManager.<name>` side by side.
`network/sunshine.nix` is the worked example. Remote desktop needs a system service, udev
rules and an audio sink on the machine, plus a small user service inside the session, and
one file behind one option covers both. That co-location is the dendritic advantage over a
rigid `nixos/` vs `home/` split.

### Home Manager integration

**What Home Manager is.** NixOS describes the machine: the kernel, the drivers, the
services, the list of installed programs. It stops at the edge of the home directory.
Home Manager is a separate project that applies the same idea inside `~`: dotfiles, shell
setup, editor settings, per-user background services, declared in the same language and
kept in this same repo. Two layers, one repo, one rebuild command.

The split decides where an edit goes. A driver, a daemon, a firewall port or a system font
is NixOS. A config file under `~`, a user service, or an app's own settings is Home
Manager. Anything that needs both is one feature file holding both halves
(*Cross-layer features*).

Home Manager runs as a **NixOS module** (integrated) for this desktop machine. It is the
simplest path and keeps one `nixos-rebuild` as the single activation command. User config
is authored as `flake.modules.homeManager.<name>` modules; `mkHost` (see *Profiles,
roles, and hosts*) wires them into `home-manager.users.simmeringc.imports`.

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
the full evaluated NixOS system config. The user layer can read what the machine already
decided instead of restating it, and it only goes that way (for example, gating a GUI app
on `osConfig.my.roles.graphical`; see *Profiles, roles, and hosts*). In the **standalone**
path there is no system config, so `home.nix` injects a stub `osConfig` (both roles on) via
`extraSpecialArgs`; set `graphical = false` there for a headless target.

The stub carries **only `my.roles`**, not the rest of the `my.*` namespace. So a Home Manager
module that reads any other system option through `osConfig` (for example
`osConfig.my.desktop.environment` or `osConfig.my.power.*`) must default it with `or`:
`osConfig.my.desktop.environment or "gnome"`. A bare access throws `attribute 'desktop'
missing` and breaks the `homeConfigurations` output, since the stub has no such attribute.
The conventions list restates this; the worked example is `desktop/niri/notification-jump/notification-jump.nix`.

### Profiles, roles, and hosts

A host should not flip fifteen feature toggles. Instead it picks a **profile**, and the
profile sets **roles** that features gate on. A profile is a statement about the machine
("this one is a workstation"). A role is a capability that follows from it ("this machine
has a screen"). Features check the capability, never the profile name, so adding a profile
later touches no feature.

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

## Conventions (follow these when editing)

- **Document as you go (required).** Every file and every non-obvious choice is
  commented in plain English. This is a hard rule, not a nicety. See *Documentation and comments*.
- **Em dashes sparingly** in code, comments, and docs: prefer periods, colons, commas,
  or parentheses where they read as well (the global rule is do-not-overuse, not a ban,
  and this bullet now matches it).
- **Store modules under `flake.modules.<class>.<name>`** (*Module storage*). Contribute to an existing
  `<name>` to merge into that aspect; pick a new `<name>` for a new aspect.
- **Never name a real module `default.nix`** — it is an entry point, not a module (*Repository layout*).
- **Options namespace is `my.*`.** All custom options live under `my.` (for example
  `my.desktop`, `my.storage`, `my.security`). Never invent a second namespace.
- **One concern per file.** If a file does two unrelated things, split it.
- **Organize folders by concern, never by module class** (*File and folder conventions*).
- **Prefer a `programs.*` module over a bare package** when one exists, so config is
  declarative. Package-only is an acceptable starting scaffold. See *Application config*.
- **Keep user software at the user level.** Install user apps as
  `flake.modules.homeManager.*` features; use a system-level `programs.*` (nixos class)
  only when it genuinely must be system-wide.
- **Default `osConfig` reads beyond `my.roles`** with `or`, e.g.
  `osConfig.my.desktop.environment or "gnome"`, or the standalone `homeConfigurations`
  output stops evaluating (*Home Manager integration*).
- **Composition with `mkDefault` / `mkForce`.** Features set sane defaults with
  `lib.mkDefault`; hosts override with plain values; use `mkForce` only when you must
  and leave a comment saying why.
- **Hosts contain no `pkgs.*` package lists of substance.** A host declares features
  and host-specific facts (hostname, hardware vendor, disk). Packages belong to the
  relevant feature.
- **Keep the entry point (`flake.nix`) thin.** No business logic; it only hands
  `modules/` to import-tree.
- **The staged boot layers have landed; do not switch one off or add one speculatively.**
  disko, LUKS with TPM2 unlock and lanzaboote are on in `modules/hosts/nixos-scepter.nix`, landed
  one at a time with boot verified between each; impermanence was declined
  (`backlog/2026-09-04_impermanence.md`). The order and its reasoning are in
  `backlog/2026-08-19_staged-rollout.md`.
- **Don't bump `system.stateVersion`** (*This machine*). Changing it is a migration, not a cleanup.
- **Preserve the passwordless `nixos-rebuild` rule** for `simmeringc` (`base/users.nix`);
  the agent workflow depends on it.
- **Pin and root the toolchain of every project we own.** A project that depends on a
  specific tool version gets its own rev-pinned `flake.nix`, a committed `flake.lock`, an
  `.envrc`, and a one-time `direnv allow`. Without that last step the pin is inert. See
  *Per-project toolchains*.
- **Format and lint before declaring done:** `nix fmt`, `statix check`, `deadnix`,
  and `nix flake check`. A dev shell provides these.
- **Scan for secrets before every commit (required).** This repo is public on GitHub and
  the Nix store is world-readable, so a committed secret is an exposed secret, and git
  history keeps it exposed even after a later removal. Before staging, review the diff
  (`git diff --cached`) for tokens, API keys, passwords, private keys, `.credentials.json`
  or keyring material, and anything in the *Application config* secrets bucket. A secret that genuinely
  must live in the config goes through the sops-nix layer (`security/sops.nix`: encrypted
  in `secrets/secrets.yaml`, decrypted to `/run/secrets` at activation), never as
  plaintext. When unsure, leave it out and ask.

### Documentation and comments (required)

A config is only as maintainable as it is readable. Because modules are small and
edited by both humans and AI with little surrounding context, **the comments are the
context.** Treat them as part of the code, not decoration.

**Every module file must:**

1. **Open with a header comment** stating *what concern this file owns* and any
   non-obvious *why*. One to three lines for an ordinary module. A module with real
   landmines may run longer, but only for the whys that stop someone breaking it, and
   never as narrative. If it wants paragraphs, it wants a
   `subsystems/` record and a line in the layout tree.
   Look at the existing files for the house style:
   ```nix
   # TPM2 unlock of the encrypted root: no passphrase at boot on this machine, the
   # passphrase everywhere else.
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
   `my.desktop.environment = "niri";` is fine; anything with a reason gets the reason.

5. **Flag preserved behavior and landmines.** When a line exists to match the
   pre-migration system, mirror an upstream default, or must-not-be-removed, say so
   (for example the passwordless-sudo note in `base/users.nix`). These comments
   prevent an agent from "cleaning up" something load-bearing.

6. **State the claim; point at files; never point into one.** This is the whole citation
   posture, in three parts. A comment says what it needs in its own words: "app-managed
   state, left to the app", "cross-layer, a NixOS module and a Home Manager module in one
   file". When the full story lives elsewhere, name the file
   (`backlog/2026-08-19_staged-rollout.md`, a `subsystems/` record) and stop there. And
   never reference a location inside a document: no README sections, no section numbers
   in any document, no coordinates of any kind, with no exceptions anywhere in the tree,
   vendored patches and shipped skills included. A file pointer fails loudly and follows
   a rename mechanically; a coordinate keeps resolving to the wrong place, silently,
   forever. The pre-commit hook greps for both forms and refuses the commit, so a
   violation cannot land quietly; when it fires, fix the prose, never bypass. (A document
   may still use its own internal section numbers for itself: a file is edited as a
   unit.)

7. **Keep history in git, not in comments.** No dates, no "landed 2026-08-08", no
   record of what was tried, removed, or came back. `git log` already has it, and a
   comment describing a past state is a comment that is already wrong. Describe the
   code as it is now. If the history matters, it belongs in that subsystem's record.

**Maintenance rule:** a comment that no longer matches the code is a **bug**; fix it
in the same edit that changes the code. Stale documentation is worse than none. When
a feature ships disabled, document *why it's disabled* and *what enabling it depends
on*, right at the toggle.

**Keep this README and `subsystems/` in sync with the repo (required).** The README is the
source of truth; treat updating it as part of the change, not an afterthought. In the
**same commit** that changes the repo, update every place that now disagrees with reality:

- **Structural changes** (a new flake output, a new `my.*` option, a new convention, a new
  command) **must** be reflected wherever they now disagree with reality: the relevant
  mechanics, the commands, and any `subsystems/` record covering that area. A *new* subsystem,
  backlog file or feature folder adds its line to the layout tree in the same commit as the
  thing itself, and *Repository layout* carries a check for each of those three lists. Run it
  rather than trusting the edit.
- **The layout tree is the index of this repo, and it is exhaustive at the level it shows.**
  Every folder under `modules/features/`, every subsystem and every backlog file has a line,
  so adding one of those adds a line in the same commit — and it carries three checks that
  prove the tree still matches the filesystem. Run them; do not trust the edit. An
  exhaustive list is only safe because it is verified: this tree named every genre folder
  before, went unchecked, and was missing two.
- **A tree line is a path and a label, never a paragraph.** One line, under about 85
  characters of label. Detail belongs in that file's own header (rule 1 above), and
  duplicating it here is how this section once grew to a single 9,000-character line. A
  concern that needs explaining at length gets a `subsystems/` record instead.
- **Sections are referenced by name, never by number, and nothing outside this file
  references them at all.** That is precisely what lets this document be reordered: a heading
  can move without breaking anything, anywhere. Keep it that way. If a rule here needs to
  reach a module, the rule belongs in the module (rule 6 above), not behind a pointer.
- **No line in this README may exceed 120 characters** outside fenced code blocks.
  That cap is the backstop for every rule above it.
- **Smaller changes** still get a doc touch wherever they affect anything documented (an
  option name, a path, a command, a default).
- A README or `subsystems/` record that no longer matches the repo is a **bug**, the same as a
  stale comment. If a change genuinely affects nothing documented, that is fine; do not
  invent documentation, just keep what exists true.

The goal: a reader (or agent) can open any single file and understand what it does,
why it exists, and what they must not break, without reading the whole tree.

### File and folder conventions

**The naming rules are global and live in `~/.claude/CLAUDE.md`** (source:
`modules/features/ai/claude/CLAUDE.md`), because they are not specific to this repo.
In short: lowercase kebab-case for everything, and when a file takes a date, it is ISO
and leads the filename (`subsystems/recovery/2026-08-15_niri-session-restore.md`). Which
files take one is governed here by the record-directory rule below, which is stricter
than the global default. Read that file for the rest; what follows is what this repo adds.

**A leading `_` marks a non-module living inside `modules/`.** import-tree skips
`_`-prefixed paths, which is the only reason `_claude-desktop-package.nix` (a
`callPackage` derivation, not a flake-parts module) does not break evaluation. Use it
for package derivations and templates. Everything else under `modules/` must be a
flake-parts module, and getting this wrong fails at eval with an unhelpful error.

The global exceptions all have instances here, so recognize them before "fixing" one:
the `.qml` files under `desktop/niri/niri-desktops/plugin/`, `desktop/system-settings/` and
`security/privacy-indicator/plugin/` are PascalCase because the QML engine resolves a type
from its filename; `mkHost.nix` is camelCase because it declares `flake.lib.mkHost`;
`SUMMARY.md` is the one file of a breach sweep the outputs `.gitignore` lets through, by
name, and `SKILL.md` is found by name by Claude Code. Vendored content keeps upstream's naming
(`ai/claude/skills/prompt-master/`, `dev/shell/p10k.zsh`), as does the client report
spec in `skills/report-context/SKILL.md`, which is another organization's convention.

**Everything under `subsystems/` and `backlog/` carries a leading ISO date**: the date the
file was first written, set once and never changed, however long it is amended afterward.
Runbooks, roadmaps and the style guide included, with no exceptions; wearing its age is
part of what makes a record a record, and an edited-in-place file simply keeps its
original date while its content stays true. The only undated names are the ALLCAPS
interface files, which are not documents of this rule's kind: tools read and write them by
exact name (the sweep protocol's `SUMMARY.md`, whitelisted by the outputs `.gitignore`;
`NOTES.md` sits inside a dated run directory). Modules and this README sit outside the
record directories and follow the global default, which leaves maintained files undated.
The four dated run directories are `subsystems/security/outputs/<date>/`,
`subsystems/storage/outputs/<date>/`, `subsystems/color-management/measurements/<date>/`
and `subsystems/audio/measurements/<date>/`; all four follow the global rule (date-only
name, `NN-` stage prefixes inside where stages are kept, an ALLCAPS entry point).
`base/generations.nix` emits the same ISO format into boot-menu labels.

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
  `ai/claude/claude-code.nix` beside `ai/claude/CLAUDE.md`,
  and `home-manager/home-manager.nix`. Name the module file for the folder or the tool,
  never `default.nix` (that is a reserved entry-point name, *Repository layout*).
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

### Application config: declarative vs app-managed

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
  OAuth tokens), declare it through sops-nix (`security/sops.nix`).

For a config file the app rewrites live (theme, model, window state):

- If the program's Home Manager module offers a **writable merge** (for example
  `programs.zed-editor` with `mutableUserSettings = true`, which deep-merges declared
  settings into the real file and leaves it writable; this repo used it until Zed was
  removed on 2026-09-02), use it: you get declarative defaults *and* live in-app edits.
- If the module only writes a **read-only symlink** and the app rewrites that file (for
  example `programs.claude-code`'s `settings.json`), prefer to leave it app-managed.
  Owning it makes the file read-only and breaks the app's live writes. Declare only the
  parts the app does not rewrite (package, `CLAUDE.md`).

**The escape hatch, when an app rewrites its own settings file but some keys must never
drift: pin those in a system policy file the app merges, and leave the user's file alone.**
Claude Code's is `/etc/claude-code/managed-settings.json` (written via `environment.etc`),
whose keys merge over and outrank the user's `settings.json`, so the pinned few are fixed
while theme and every other live preference stay app-managed.

`modules/features/ai/claude/` is the worked example, and the only place the specific keys are
listed — enumerating them here would be a second copy that goes stale on the next edit to
that module. The shape it shows: declare the package, the global `CLAUDE.md` and the
`commands/`, `skills/` and `scripts/` directories; pin policy in managed settings; leave
`settings.json`, session state, history, caches and `.credentials.json` alone. The
statusline script is `scripts/statusline.sh` in that module, pointed at by the
managed-settings block in `claude-code.nix`.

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

### Display scaling: fix it at the compositor, never per app

**Convention: no per-app scale environment variables.** `QT_SCALE_FACTOR`, `GDK_SCALE` and
friends do not merely become redundant once the output scales are right, they *multiply*
with them: an explicit 1.5 on a 1.5 display yields 2.25x. If an X11 app comes up the wrong
size, an output scale is wrong. Fix the output, not the app's wrapper.

The reason it works that way, and the exceptions that do need an in-app setting, are in
`subsystems/device-management/2026-08-19_display-scaling.md`: X11 clients share one global
`Xft/DPI` published by xwayland-satellite, derived from the smallest scale across *all*
outputs including invisible ones. That document also carries the debugging entry point
(`dump_xsettings`) and two corrections this section had been carrying wrong.

### Per-project toolchains: pin the flake, then root it with direnv

Everything this repo installs rides `nixos-unstable`, so a routine input bump (Security Manager's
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
`import-tree`. The `perSystem` idiom in *Toolchain and inputs* describes *this* repo, which is many modules
evaluated across a system list (`modules/flake/shells.nix`); a single-target project gains
nothing from that machinery and should not import it. Do not "fix" a project flake to match
this one.

**Then run `direnv allow` once in the directory. Until that happens the pin is inert.**
`flake.lock` names a store path but does not claim one, and `nix-collect-garbage` never reads
it, so before the first allow the pinned toolchain survives only by coincidence. `direnv
allow` registers the devshell profile as a real GC root and ends the coincidence.

What that command writes, which of those paths the backup keeps, why a restic restore needs
no re-allow but a clone does, and why bumping the pinned rev is the moment cheap rollback
ends: `subsystems/nixos-operations/reference/2026-08-19_direnv-gc-roots.md`.

**Scope this to our own repos.** `direnv allow` grants a directory the right to execute its
`.envrc` on every `cd`, and `.envrc` is arbitrary shell controlled by whoever wrote the
repo. For a cloned third-party project, read the file before allowing it. Blanket-allowing
clones would hand every upstream author a shell on this machine, which is not a trade the
rest of the security layer would survive.

Worked example: the `dragonstar` Godot project pins a nixpkgs rev in its own repo. It lives
on the vault, not in this fresh home; copying it back and running `direnv allow` once
re-roots it. The system-wide Godot in `gamedev/godot.nix` stays on unstable for everything
else. Which version it pins is recorded there, not here.

---

## Toolchain and inputs

What the mechanics and the conventions are built on, with the documentation for each.

**Core.** Flakes and the NixOS module system, plus:

- [flake-parts](https://flake.parts/) ([repo](https://github.com/hercules-ci/flake-parts)):
  the module system structuring our flake (`mkFlake`, `perSystem`, `flake.*`).
- [vic/import-tree](https://github.com/vic/import-tree): auto-imports every file
  under `modules/`; the `import-tree ./modules` in `flake.nix`.
- [Home Manager](https://github.com/nix-community/home-manager)
  ([manual](https://nix-community.github.io/home-manager/)): user environment,
  integrated as a NixOS module (*Home Manager integration*).
- [NixOS options search](https://search.nixos.org/options) and
  [Home Manager options search](https://home-manager-options.extranix.com/): verify
  option names and paths instead of guessing (the `mcp-nixos` MCP server did this live
  until it was switched off on 2026-09-02).

**The dendritic pattern**, consulted when verifying this repo is to-spec:

- [mightyiam/dendritic](https://github.com/mightyiam/dendritic): the formal pattern
  definition. Source for the `flake.modules.<class>.<name>` plus `deferredModule`
  storage convention this repo follows (*Module storage*).
- [The Dendritic Pattern with flake-parts (nix-book)](https://saylesss88.github.io/flakes/dendritic_flake_parts.html):
  a practical, code-first walkthrough; the closest match to how this repo is wired.
- [DeepWiki: Dendritic Pattern (vic/import-tree)](https://deepwiki.com/vic/import-tree/4.4-dendritic-pattern):
  explains the module-per-file rule and `deferredModule` value-merging.
- [NixOS Discourse: the dendritic pattern](https://discourse.nixos.org/t/the-dendritic-pattern/61271):
  community discussion and rationale.
- [Dendrix](http://dendrix.oeiuwq.com/Dendritic.html): community-driven dendritic
  configs (the ecosystem our `flake.modules` output is shareable with).

**Dev UX:** `direnv` with `nix-direnv`; `perSystem` devShells per project (pinned and
GC-rooted per *Per-project toolchains*); LSP via `nixd`; lint via `statix` and `deadnix`;
format via `nixfmt`; inspect with `nvd`, `nix-diff`, and `nix-tree`.

**Avoid:** `flake-utils` (superseded here by `flake-parts` and `import-tree`); manual
import wiring; per-host config duplication.

---

## This machine (current ground truth)

| Fact | Value |
|---|---|
| Hostname | `nixos-scepter` |
| Primary user | `simmeringc` (Conner Simmering) |
| Profile | `workstation` (`my.profiles.workstation.enable`): desktop + GUI apps + full dev |
| Desktop | niri + Noctalia shell (`my.desktop.environment = "niri"`); `headless` is the only other value |
| nixpkgs | `nixos-unstable` |
| `stateVersion` | `26.05`. **Never** bump casually; see `man configuration.nix` |
| Agent rebuild | passwordless `nixos-rebuild` for `simmeringc` is wired and must stay |

**What is enabled is deliberately not listed here.** `modules/hosts/nixos-scepter.nix` is that
list, it is the one that actually builds, and unlike a table it cannot go stale. Read it
before changing a feature (rule 1 of the agent checklist); the hardware it points at is
`hardware/nixos-scepter.nix`, whose scan half is generated and whose disko half is authored.

---

## Everyday commands

An index of what there is to run, not a manual. Where a command needs explaining, the
explanation is in the module header that declares it or in the subsystem record named
beside it, never here.

```bash
# Rebuild this machine (passwordless for simmeringc):
sudo nixos-rebuild switch --flake ~/nixos#nixos-scepter

# Bootstrap / re-bootstrap (regenerates hardware/<hostname>.nix if missing):
bash ~/nixos/nix-init.sh

# Apply only the dotfiles (Home Manager) on a non-NixOS machine:
home-manager switch --flake ~/nixos#simmeringc

# Pre-commit hygiene. The `unknown flake output 'modules'` warning is expected and benign;
# deadnix excludes hardware/ because the scan half of that file is generated output.
nix fmt && statix check ~/nixos && deadnix --exclude ~/nixos/hardware ~/nixos && nix flake check ~/nixos

# Inspect what a rebuild would change (nvd is on the system PATH, base/nh.nix):
nixos-rebuild build --flake ~/nixos#nixos-scepter
nix store diff-closures /run/current-system ./result   # always available
nvd diff /run/current-system ./result                  # prettier

# Dev shell (nixd, statix, deadnix, nvd):
nix develop

# Garbage collection. The weekly automatic GC (base/nix.nix) is generation-preserving: it
# frees dead store paths only. Pruning generations is always a deliberate manual act:
sudo nix-collect-garbage --delete-older-than 30d   # drop generations older than 30 days
sudo nix-collect-garbage -d                        # drop ALL old generations (keep current)
nix-store --optimise                               # one-off dedupe of the existing store

# Update inputs, reviewed (Security Manager; subsystems/security/plans/). The weekly `pull` timer
# is unarmed on this host (my.security.manager.updates.autoPull = false), so all four are by hand:
security-manager pull      # candidate branch: flake update + build (not switch) + scan + triage
security-manager status    # quarantine clocks and verdicts
security-manager report    # read the committed candidate review
security-manager apply     # merge gate: fresh rescan, merge, switch (the only accept)

# Update inputs, raw. BYPASSES the Security Manager quarantine and review; emergencies only:
nix flake update --flake ~/nixos && sudo nixos-rebuild switch --flake ~/nixos#nixos-scepter

# Scan data before importing it (Security Manager ingest). Stage batches under
# /var/lib/security-manager/ingest, never in $HOME:
security-manager-ingest-signatures                      # refresh ClamAV signatures (needs network)
security-manager-ingest-sandbox <batch> <cmd> [args]    # run one scanner, read-only and offline

# Tailnet (network/tailscale.nix; subsystems/network/2026-09-03_tailnet-and-tailcat.md for what
# is exposed over it, tailnet lock, and the rejoin after a reinstall). One browser login per machine:
sudo tailscale up
tailscale status                  # peers and their 100.x addresses
tailscale lock status             # tailnet lock is on; a fresh node must be signed from the Mac
systemctl --user status taildrop  # network/taildrop.nix: received files land in ~/inbox on their own

# Mullvad (network/mullvad.nix; subsystems/network/2026-10-25_mullvad.md):
mullvad account login
mullvad connect
mullvad status

# Proton VPN (network/proton.nix; subsystems/network/2026-10-25_proton.md).
# Free and paid are the same app; the account picks the servers. Log in in the window:
protonvpn-app

# Remote desktop (network/sunshine.nix; subsystems/remote-desktop/2026-08-17_pairing-runbook.md for
# first-run pairing, which has a mislabelled field):
systemctl --user status sunshine
journalctl --user -u sunshine -n 50 | grep -E 'Screencasting|Selected monitor|encoder'

# niri workspace layout (desktop/niri/workspace-layout/; subsystems/window-management/):
wslayout show             # the live layout as a tree (--json for the model both GUIs read)
wslayout capture <name>   # save the active workspace's arrangement (--all for every workspace)
wslayout restore <name>   # put it back (--plan previews as JSON; --dry-run prints actions)
wslayout desktop move 3 1 # reorder workspaces; labels renumber (also: lane move/order,
                          # window send/newlane — the niri-desktops plugin owns the bookkeeping;
                          # a workspace moves DISPLAYS by drag or menu, or the plugin's
                          # moveDesktopTo over IPC — no wslayout wrapper)
wslayout gui              # System Settings at the Workspaces section (also: system-settings gui)

# Session across a reboot (subsystems/recovery/). The snapshot timer and the login restore are
# off on this host (my.desktop.niri.sessionRecovery.enable = false), so these are the manual path:
wslayout session save     # snapshot now (~/.local/state/wslayout/session.json)
wslayout session restore  # put it back now (--force: again, even if login already did)
wslayout undo             # reopen the last closed window (--list to see the stack)

# Re-measure mouse DPI when two mice stop feeling alike (input/mouse-dpi/, whose header has
# the ratio-versus-absolute rule). Rebuild and REPLUG after: hwdb is read on device appear.
measure-mouse-dpi                            # ratio between mice; prints my.input.mouseDpi
measure-mouse-dpi --reference "MX Master"    # name the one whose speed you like
mouse-dpi-tool /dev/input/event12            # one mouse's absolute DPI (eDPI math)
```

---

## For the agent editing this repo

Every rule below is stated in full in the section named beside it. This is the order to
apply them in, not a second copy of them.

1. **Read this file**, then read the host file (`modules/hosts/nixos-scepter.nix`) to see what is
   enabled before changing a feature.
2. To add capability, **write or extend a feature module under `flake.modules.nixos.<name>`
   (or `homeManager`) that declares a `my.*` option**, then enable that option in the host.
   Merge into an existing aspect name, or pick a new one. Do not inline it into a shared base.
3. Keep modules single-concern and small; that is what makes your edits safe.
4. Comment every file and every non-obvious line (*Documentation and comments*), which
   sets a ceiling as well as a floor: no history, no dates, no narrative.
   Over-documenting is its own defect, and it is the one this repo has had.
5. Do not switch off a boot layer (disko, LUKS and TPM2, lanzaboote) or add one
   speculatively (*Conventions*).
6. Verify with `nix flake check` and a `nixos-rebuild build` before claiming success, and
   report failures with their output (*Conventions*).
7. Never hand-edit the generated scan half of `hardware/<host>.nix` (the disko half is
   authored), and never bump `stateVersion`.
8. Update this README and the affected `subsystems/` record in the same commit
   (*Documentation and comments*).
9. Scan the staged diff for secrets before committing (*Conventions*). The store is world-readable and
   this repo is public.

---
