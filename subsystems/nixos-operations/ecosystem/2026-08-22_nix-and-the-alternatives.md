# 2026-08-22_nix-and-the-alternatives.md: the outside world on the day we surveyed it

_Snapshot: 2026-08-22. Status: **SURVEYED, DECISION WAS TO STAY ON NIXOS. NOTHING BUILT.**
Written the week Omarchy 4.0 shipped and the Omacom Foundation launched, because both
landed at once and the question "should this machine move" became worth answering on
evidence instead of impression. Every figure below was taken on the date above from
GitHub's API, the Omarchy source tree at commit `2c247e3`, and this machine — not from
commentary about them. The point of the file is the revisit table at the end: claims
written down so a later reader can see which came true._

## Why this directory exists

`plans/` says what we intend to build and `reference/` says how something works. Neither
fits a survey of things we do not control: another distribution's architecture, an
upstream roadmap, who is funding whom. Those change on their own schedule and they change
what we should do, so they get recorded with a date and revisited rather than maintained.

A survey written without falsifiable claims is worth nothing later. Every forward-looking
statement here carries a date to check it by.

## Where this machine stood

| Fact | Value on 2026-08-22 |
|---|---|
| Release | `26.11.20260805.b7c2ada (Zokor)`, tracking unstable |
| `boot.initrd.systemd.enable` | `true` |
| Activation scripts | one, `nixosManagerSubjects`; execs a binary, no `systemctl` anywhere in the repo |
| Virtualization | `libvirt` and `podman` modules enabled, never used: 0 domains, 0 pools, 0 images |
| libvirt `default` network | defined, `inactive`, autostart off |
| QEMU | 11.0.2, with `virtio-gpu-gl` and `virtio-gpu-rutabaga`; OVMF present; `virtiofsd` absent |
| CPU | Ryzen 9800X3D, 16 threads, `svm`, `kvm_amd nested=1`, 34 IOMMU groups |
| GPUs | `card1` nvidia (`renderD128`), `card2` amdgpu iGPU (`renderD129`) |
| Free space | 382 GB on the NVMe root; `/mnt/hdd-1` has 2.4 T but is SMR and must never hold a VM image |

The 26.11 release removes three things: the scripted initrd, restarting or reloading
systemd units from activation scripts, and `x86_64-darwin`. This machine was checked
against all three on the date above and none of them apply to it.

## NixOS

**Activity.** nixpkgs ran between 3,227 and 5,610 commits per week for the preceding 52
weeks. Mean of the first thirteen weeks in that window: 3,871/wk. Mean of the last
thirteen: 4,038/wk — up about 4% across the period. In the trailing 30 days, 9,306 pull
requests merged and 10,178 opened, against 11,479 open. Nix itself sat at tag `2.35.2`
with master pushed the same day, 100 merged and 508 open. 27 RFC pull requests open.

The one soft number is the second one: more opened than merged. The bottleneck is review
capacity, not contribution.

**Governance.** The picture is genuinely poor and it has not touched the code. A Steering
Committee was elected by 450 contributors under a written constitution. Five of seven
moderators resigned in September 2025. A vote of no confidence in the Steering Committee
failed in October 2025, 3 of 6 with 4 needed, deadlocked by a member resigning for health
reasons. On 2026-08-07 the Nixpkgs core team disbanded, the second such dissolution in
under a year.

That last event is the one worth understanding precisely, because it is easy to file under
the same heading as the others and it does not belong there. The core team was chartered by
the Steering Committee in September 2025 as a **governance and delegation body** — project
direction, decision-making, Foundation liaison, creating and managing teams — explicitly
meant to stay lightweight. Its two members were hands-on technical people who took it on
top of technical work, found it consumed far more than advertised, and stepped down citing
their health and friction with the Steering Committee over delegation.

In ten months they onboarded **19 new committers**, reformed the committer delegation
process, extended the merge bot, secured a GitHub Enterprise Cloud upgrade, triaged a
security advisory, and set an initial automation and AI policy. That is the machinery that
grows merge throughput, and it now has no owner. The recruitment call for the open seats
drew one applicant. The failure mode is not that people were driven out; it is that the
job has no takers.

**Money.** The NixOS Foundation runs on roughly €44k/year of operational budget with a
~€325k balance, funding `cache.nixos.org` (150+ TB) and the Hydra build farm.

**What is coming.** The item that would change how packaging is written is **dynamic
derivations** — RFC 92, accepted January 2022, a limited implementation merged
2023-09-07, now with an experimental `builder-rpc-v0` feature and proof-of-concept
projects for Haskell, npm and Go. Derivations that produce derivations: build graphs
computed at build time rather than eval time, which buys fine-grained incremental builds,
cheap import-from-derivation, and far less need for the `*2nix` generator tooling. A
working group began meeting semi-monthly in August 2026. Nix 2.36 is the version
referenced.

Infrastructure in flight: the Hydra queue runner rewritten in Rust (2026-08-13),
**Gradient**, a new Nix CI system (2026-08-22), and a nixpkgs supply-chain security
project. Tooling in this repo's lane: **SecretSpec** (releases 0.17 through 0.19 inside a
few weeks — declarative secrets with pluggable providers, an alternative to the sops-nix
arrangement here), **nix-grove** (a config framework for flake-parts, which is what this
repo is built on), **Nixtamal** for input pinning, devenv 2.2, nh 4.4.

**Four implementations now exist**: upstream Nix, Determinate Nix (commercial, 7M+
installer installs), Lix (forked February 2024, pushed 2026-08-21), and Snix (a
ground-up Rust implementation). nixpkgs is the compatibility hinge — every evaluator has
to evaluate it, which is what keeps the split healthy rather than fracturing. That hinge
holding is the thing to watch, not the number of implementations.

## Omarchy

Version 4.0.0 "Quattro", tagged 2026-08-14. The ISO is 6,273,040,384 bytes, built the
same day. Repo `version` read `4.0.0.alpha` on master at the commit surveyed.

**What Quattro is.** The entire desktop shell was reimagined in Quickshell as one
long-running process: bar, launcher, notification daemon, clipboard manager with image
previews, emoji picker, volume/brightness/media OSDs, control panels for Audio, Bluetooth,
Network, Display and Power, a lock screen with password and fingerprint PAM flows, a polkit
agent, and optional Tailscale and Dropbox widgets. Waybar, Walker, Mako, SwayOSD, hyprlock,
hypridle, swaybg and polkit-gnome were all removed. Plugins install from git with
`omarchy plugin add <git-url>`; the marketplace held 500+ at launch and a plugin
competition opened 2026-08-19. Hyprland configuration moved to Lua. SDDM logs in, limine
boots, snapper snapshots.

This matters here because it is the same toolkit every application in this repo is written
in. The bet on Quickshell became the funded mainstream choice for Linux desktop shells in
the same week.

**Why it is not a fit, on the axis that decided it.** The deciding requirement was
declarability, not rollback. Omarchy's configuration model is accumulative by design and
4.0 moved further that way:

- `/etc/skel` seeds `$HOME` **once, at user creation**, and never again.
- 84 scripts in `migrations/` mutate `$HOME` forward over time, with per-user markers in
  `~/.local/state/omarchy/migrations/`. A machine's config is a function of its install
  date plus which migrations have run plus what the user edited. It cannot be
  reconstructed from a repository, and two machines installed months apart converge only
  by accident.
- The only convergence primitive, `omarchy reinstall configs`, is destructive: it resets
  to shipped defaults and discards your changes.
- System files now ship inside two pacman packages, `omarchy` and `omarchy-settings`.
  `/usr/share/omarchy` belongs to the distribution; `~/.config` is yours. Good curation,
  and the opposite of owning your own declaration.
- There is no longer an install-onto-existing-Arch script. The supported paths are the ISO
  and dual-boot.

**Their rollback does not cover configuration.** Snapshots restore the root filesystem but
explicitly not `/home` — and every piece of Omarchy configuration lives in `~/.config`. So
a snapshot undoes a package update and cannot undo a config change. That is a different
guarantee from a generation that carries home-manager through the same switch.

**On the "agentic OS" framing.** `bin/omarchy-agent` reads a default from
`~/.config/omarchy/defaults/agent`, matches it against nine coding-agent binaries, appends
that vendor's skip-permissions flag, and execs it in a terminal under a fixed app-id. The
`agents/` tree is contributor documentation for agents working on Omarchy itself. Both are
well made and neither is an operating system property. The part of the claim that is
earned is real though: every `bin/omarchy-*` carries `omarchy:summary=`, `omarchy:args=`
and `omarchy:examples=` metadata comments that a CLI router parses into a discoverable
verb API, and the shell is IPC-driveable throughout. That is genuine agent-legible
surface — and it is the same thing this repo already built for itself as suite CLIs with
verbs over niri IPC.

**Shell scripts are not a substitute for declaration**, which was the other thing tested.
A script describes a path, not a state: nothing removes what you stop declaring,
idempotency stays the author's burden forever, there is no dry run or diff, no pinning
(the same script run a month apart produces a different machine), and no atomic apply.
[aconfmgr](https://github.com/CyberShadow/aconfmgr) is the closest Arch gets and is
actively maintained — it tracks the package list and `/etc` diffs and genuinely removes
undeclared packages. Its ceiling is `$HOME`, version pinning, build-time verification, and
typed composable options, which is most of what this repo's feature modules are.

**`omarchy-nix`** (henrysipp) is explicitly not feature parity, and its maintainer has
moved to plain Arch Omarchy and is not actively working on it. There is no bridge.

## Hyprland and Omacom

The Omacom Foundation launched 2026-08-21 with $8M, eight donors at $1M each: Michael Dell,
Jack Dorsey, Patrick Collison, Tobi Lütke, Matthew Prince, Brendan Iribe, Jason Fried and
DHH. It holds the trademarks and funds infrastructure. An Omarchy Core Team was formed
2026-08-19.

The same day the foundation launched it became Hyprland's **exclusive** sponsor: three
years with a two-year option, funding Vaxry full-time. Hyprperks, the paid subscription
tier, is to become free for everyone on **2026-10-10**, with personal donations continuing.
37signals, Butterfly and Framework were acknowledged as prior supporters.

For scale: $8M against the NixOS Foundation's ~€44k/year. The asymmetry is real. What it
buys is shell and compositor maintenance, which is not the property this machine was
selected for.

## What to check later

| # | Claim or thing to watch | State on 2026-08-22 | Check by |
|---|---|---|---|
| 1 | nixpkgs merge throughput holds | 9,306 merged vs 10,178 opened in 30d; 11,479 open | 2027-02-01 |
| 2 | Committer onboarding has an owner again | vacant since 2026-08-07 | 2026-11-30 |
| 3 | Dynamic derivations reach a released Nix | experimental `builder-rpc-v0`; WG started Aug 2026; 2.36 referenced | 2027-02-01 |
| 4 | 26.11 ships with its three removals, and this machine is unaffected | announced in the 26.05 notes; verified clear here | 2026-11-30 |
| 5 | nixpkgs stays the common target for all four evaluators | true | 2027-08-01 |
| 6 | Hyprperks actually goes free | announced for 2026-10-10 | 2026-10-15 |
| 7 | Omarchy gains a convergent config model | no; 4.0 moved the other way | 2027-08-01 |
| 8 | Omarchy snapshots cover `/home` | no | 2027-08-01 |
| 9 | Omacom's Hyprland sponsorship still running | 3 years + 2-year option from 2026-08-21 | 2029-08-21 |
| 10 | Quattro's plugin ecosystem is worth mining | 500+ at launch, unreviewed | 2026-11-30 |
| 11 | Quickshell upstream velocity rises with the funding | baseline is this date | 2027-02-01 |

## What would actually change the decision

Not funding, not governance noise, and not another distribution shipping a nicer shell.
Only these:

1. **nixpkgs review throughput falling materially and staying down** — sustained well
   below the current rate with the backlog growing. That is a supply problem and it would
   be felt here.
2. **A convergent declarative model appearing on Arch or in Omarchy** — one that removes
   undeclared state, not one that merely records it.
3. **The maintenance cost of owning this desktop exceeding what owning it returns.** Every
   control panel, OSD and lock surface here is hand-maintained; Quattro's equivalents now
   have a paid team. That gap widens on its own.

## Open items from this survey

- **A disposable Omarchy VM has not been built.** The supported path is the ISO plus a
  `cidata`-labelled NoCloud drive carrying `user_configuration.json` and
  `user_credentials.json`, which skips the wizard entirely — the documented base-image
  method for throwaway environments. Containers are ruled out: SDDM wants a seat, the
  install enables system units, and no install-onto-existing-Arch path exists. On this
  hardware the efficient shape is `-cpu host`, a balloon-backed 6 GB, `virtio-gpu-gl`
  pinned to the iGPU render node to leave the discrete card alone, a qcow2 on the NVMe,
  and a snapshot taken straight after first boot so re-testing costs seconds.
- **The libvirt `default` network has never been started**, so any guest built here has no
  network until it is. Worth making declarative rather than remembering.
- **Ideas worth stealing from Quattro**, none adopted yet: the command-metadata router that
  turns comment annotations into a discoverable verb API, the visual-verification
  acceptance-test harness, and per-event hook directories.

_Amended 2026-08-22, later the same day: the items above were picked up by the
virtualization subsystem
([`../../virtualization/2026-08-22_plan.md`](../../virtualization/2026-08-22_plan.md)) —
the VM and the network item as milestones, the steal-list as M1 deliverables. That plan
owns them now; this list stays as written._
