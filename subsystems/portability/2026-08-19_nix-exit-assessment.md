# 2026-08-19_nix-exit-assessment.md: what leaving NixOS would cost, measured

_Snapshot: 2026-08-19. Status: **assessment only, no work scheduled and none recommended
today.** Nothing in this file is a plan to migrate. It exists so that if the question is
ever forced — a hardware platform nixpkgs does not serve, a tool that will not package, or
simply a decision to stop — the answer is already costed and the exit is taken deliberately
rather than discovered halfway through. Every count below was taken from this tree at this
date and will drift; the shape of the answer will not._

## Why this is a subsystem

Portability owns one question end to end: **what does this configuration cost to leave, and
what keeps that cost from growing?** That responsibility is already discharged by modules
that live under other subsystems — the out-of-store symlink chains under `desktop/niri/`,
the standalone Home Manager door in `modules/hosts/home.nix`, the practice of keeping every
upstream change as a standalone `.patch` file beside its module rather than as an inline
`substituteInPlace`. None of those were written for portability. All of them are why the
number in this document is as low as it is, and each is a thing that can quietly stop being
true.

It has no modules of its own and probably never will. What it has is a measurement that
needs re-taking whenever the answer might have changed.

## The short answer

A working daily driver on another distribution is about a week. Feature parity minus two
subsystems is three to six weeks. After that there is a permanent tax that Nix currently
pays for free.

The reason the number is that low is counterintuitive: **the largest investments in this
repo are not written in Nix.** 19,540 lines of QML and 9,357 lines of shell and Python sit
on top of a 15,705-line Nix layer, and the Nix layer is the only part with no destination.

## The inventory

Counts taken 2026-08-19 from 177 `.nix` files, 113 `.qml` files, and the scripts beside
them.

### P1. Ports unchanged, zero work

| What | Size | Why it survives |
|---|---|---|
| QML plugins and apps | 19,540 lines | Quickshell is a normal package; the QML never mentions Nix |
| Documents | 86 `.md` | `subsystems/`, `backlog/`, the README's paradigm half |
| `config.kdl`, `config.toml`, `p10k.zsh`, dotfile bodies | — | Already out-of-store: 44 `mkOutOfStoreSymlink` sites across 15 modules point at the working tree, so the running system reads these files directly and a rebuild is not in the loop |

The out-of-store practice was adopted for edit latency, not portability. It is worth
naming as the single biggest reason this exit is cheap: those files are already
distro-independent artifacts that Nix merely places.

### P2. Ports with mechanical work, days

| What | Size | Destination |
|---|---|---|
| Home Manager dotfile layer | 63 `flake.modules.homeManager.*` features | **Unchanged.** Home Manager runs on any distribution; `modules/hosts/home.nix` already exposes `flake.homeConfigurations.simmeringc` for exactly this and documents its own caveats |
| systemd units | 49 declarations across 36 files | Hand-written `.service` and `.timer` files. Tedious, not hard; the unit bodies are already plain systemd |
| Package sets | 74 `systemPackages` / `home.packages` sites | `pacman`/`dnf` lists, mostly one-to-one |
| Secrets | sops + age, `secrets/secrets.yaml` | **Unchanged.** sops-nix is wiring around plain sops; the ciphertext, the age key and `restic/password` + `vault/keyfile` are all distro-independent. Replace the wiring with a systemd unit that runs `sops -d` at boot |
| Data layer | LUKS2, btrfs, restic, the B2 repo, `/mnt/hdd-1` | **Unchanged.** None of it knows what distribution mounted it. This is the part that would have been genuinely dangerous and it is not |

The Home Manager row is the load of the whole assessment. It means the desktop — every
keybind, every terminal setting, every Claude skill, the niri config itself — arrives on the
new machine by running one command that already exists in this repo.

### P3. No destination, must be rebuilt or abandoned

| What | Size | What happens |
|---|---|---|
| The `.nix` glue itself | 15,705 lines, 177 files | Deleted. Its job is done by the two lists above |
| Generations, rollback, boot-menu identity | `base/generations.nix`, `base/nixos-manager/` (3,502 lines) | **Dies.** Closest replacement is btrfs snapshots plus snapper and grub-btrfs, which snapshots a filesystem rather than a built system definition. `subjects.tsv` and the ISO-labelled boot entries have no analogue |
| Airlock (renamed `security-manager` 2026-08-23) | `security/security-manager/` (5,891 lines, 33 files) | **Dies as designed.** The quarantine model depends on `nix flake update` producing a reviewable candidate closure that can be evaluated before it is switched to. Neither pacman nor dnf has a candidate closure. A weaker version over package-manager transactions is possible; it is not the same product |
| `security/store-verify.nix`, `security/persistence.nix` | — | Deleted. Both are Nix-store integrity, not system integrity |
| Atomic switch | — | Gone. A broken update becomes a broken machine rather than a boot-menu entry |

Note the split inside the Quickshell app investment. Four apps, 19,131 lines total:
`device-manager` (4,123) and `disk-manager` (5,615) are about displays, sound, disks and
backups and port intact. `nixos-manager` (3,502) and `security-manager` (5,891) are about Nix and do
not. Roughly half the app work survives, and which half was decided by subject matter years
before the question was asked.

## The recurring tax: the patch set

This is the part that is not a migration cost at all. It is a bill that arrives forever
after.

Nineteen patches are carried against six upstream packages:

| Upstream | Patches | What they buy |
|---|---|---|
| `niri` | `srgb-clamp`, `hide-spare-lane`, `niri-ipc-geometry` | sRGB clamp on the wide-gamut panel, spare-lane suppression, tile position in workspace view |
| `noctalia-shell` / `noctalia-qs` | `lane-rename`, `tray-order`, `tray-group`, `toast-align`, `bar-glyphs`, `lock-clock`, `switcher-cycle`, `niri-desktops`, `keybind-cheatsheet`, `quickshell-niri-reconnect`, `hide-spare-lane` | Most of what makes this bar this bar, plus the event-stream reconnect that fixed five stale-shell episodes |
| `voxtype-onnx` | `ctc-words-mode`, `osd-late-monitor-height`, `osd-fresh-waveform`, `strip-model-punctuation` | Dictation accuracy and the OSD placement fix |
| `eyedropper` | `eyedropper-builtin-loupe-picker` | The colour picker that does not capture an invisible output |
| `laurel` | (attrs only) | Audit log ACL |

On Nix each is `overrideAttrs` plus a patch file — roughly ten lines, the build result is
cached, and a broken rebase fails at build time before anything switches. Elsewhere it
becomes six locally maintained source packages that must be rebuilt and re-rebased on every
upstream release, by hand, with no cache and no atomic failure mode.

Four further files build packages from source outright
(`ai/claude/_claude-desktop-package.nix`, `ai/grok-build.nix`, `ai/grok-bot.nix`,
`desktop/niri/niri-colorpicker/niri-colorpicker.nix`; a fifth, `ai/buzz.nix`, has since
been deleted). Same story, smaller.

**This is the honest reason not to leave.** Not the 15,705 lines — those are replaced by
config files and unit files that any distribution accepts. It is that six packages currently
carry local changes at a cost of ten lines each, and that price is specific to Nix.

## If it ever happens: the order

Not a plan. The sequence that avoids the failure mode, which is discovering the exit cost
while the machine is already half-migrated on the only machine there is.

1. **Prove the standalone door first, on hardware that is not this one.** Run
   `home-manager switch --flake ~/nixos#simmeringc` on a foreign distribution and find out
   what breaks. This has never been done. Everything downstream assumes it works, and it is
   the cheapest possible test of the assumption.
2. **Rebuild the six patched packages** on the target's packaging system and confirm each
   patch still applies. Do this before touching the running machine. If this step is
   miserable, stop here: the answer is to stay.
3. **Verify a restic restore** from the B2 repo onto the target. The data layer is
   distro-independent in principle; prove it in practice while the NixOS machine still boots.
4. **Translate the 49 systemd units and the package lists.** Mechanical, and safe to do
   ahead of time.
5. **Decide explicitly what replaces rollback**, or accept its absence in writing. Do not
   discover this after the first bad update.
6. **Only then reinstall**, with the NixOS generation still on disk as the way back.

## What keeps the cost low, and must not regress

These are the standing obligations of this subsystem. Each is currently satisfied.

- **Keep upstream changes as standalone `.patch` files.** A patch beside its module is a
  portable artifact. The same change made with `substituteInPlace` or an inline `sed` in a
  `postPatch` is Nix-shaped and has to be reverse-engineered later.
- **Keep behavior in QML and shell, not in Nix.** Every line of logic that lives in a
  `.qml` or a `.sh` file is a line that ports. Nix expressions that compute behavior rather
  than place files are the expensive kind.
- **Keep the out-of-store symlinks.** They exist for edit latency and they double as the
  proof that those files do not need Nix to be read.
- **Keep `modules/hosts/home.nix` working.** It is the exit door and it costs nothing to
  maintain. It is also currently unexercised, which means it is a door nobody has opened.
- **Keep secrets in sops rather than a Nix-native mechanism.** Already true.

## Open, unverified

- **Package availability on a target distribution has not been checked.** niri, Quickshell,
  Noctalia and voxtype are all served by nixpkgs today; whether Arch, Fedora or anything else
  ships them, at what version, and how far behind, is unknown and is the first thing step 2
  would answer.
- **The standalone Home Manager output has never been built on a non-NixOS machine.** Its
  own header documents the caveats it expects (system-layer things stay with the host OS,
  only `x86_64-linux` is wired). Those are predictions, not results.
- **No replacement for the Airlock review model has been designed.** The assessment above
  says it dies; it does not say what an update review looks like without a candidate closure,
  and that question is worth answering on its own merits even while staying on NixOS.
