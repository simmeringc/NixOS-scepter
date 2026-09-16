# 2026-08-23_package-surface.md: where every piece of software comes from

_Snapshot: 2026-08-23. Status: **SURVEYED; REVISIT AT THE NEXT AIRLOCK UPGRADE.** A map
of the package supply surface: which registry or vendor each piece of software arrives
from, what pins it, and what updates on its own. Compiled the same day TMOG, Buzz and
herdr were removed and Airlock's auto-pull was paused, so the tables below are the
post-removal state. Subject: the whole closure; `flake.nix`; the off-registry fetches
under `modules/features/`._

## Why this document exists

The breach sweep (`protocols/2026-08-23_breach-sweep.md`) can prove the bits on disk are
the bits that were built. It cannot say who to trust for the *next* bits. That question
decomposes by channel, and the channels turn out to form three rings with sharply
different properties. Knowing which ring a package sits in is most of knowing its risk.

## Ring 1: the nixpkgs registry (the bulk)

Roughly 3,200 store paths in the running system's closure, all but the handful below
built by the NixOS build farm from recipes reviewed in the public nixpkgs repo, signed
with the one cache key this machine exclusively trusts (`supply-chain.nix` pins it with
mkForce), fetched over one substituter, and re-hashable at any time. Builds run in a
no-network sandbox (`sandbox = true`, no fallback); the only network a build ever gets
is the download step, which must produce bytes matching a hash pinned in advance.

Update path: `airlock pull` — candidate branch, build, vulnxscan, triage, quarantine
(7d trusted / 30d unknown), human review, apply. **Paused 2026-08-23**: the weekly
timer is disarmed (`my.security.manager.updates.autoPull = false`) while the system is being
set up; the pipeline stays hand-callable and nothing updates on its own.

What the registry does and does not provide: integrity, provenance, CVE response, and
recipe review — not an audit of upstream source for malice. No registry anywhere
provides that; the 2024 xz backdoor reached nixpkgs like every other distro and was
caught by the wider community in weeks.

## Ring 2: vendor-fetched, but hash-pinned by this repo

Foreign origin, frozen bytes. Nix's integrity guarantee applies in full — the pinned
hash means the bytes cannot change silently — but no registry reviewed them; the trust
decision was made here, per package, and is recorded in each module's header.

| Package | Upstream | Form | Pin |
|---|---|---|---|
| Claude Desktop | downloads.claude.ai | .deb | version + hash in `_claude-desktop-package.nix` |
| Grok Bot | downloads.cursor.com | .deb | version + hash in `grok-bot.nix` |
| bgutil-pot | GitHub source | source build | rev + hash in `bgutil-pot.nix` |
| Noctalia cheatsheet asset | noctalia-dev GitHub | git fetch | rev + hash in `noctalia-keybind-cheatsheet.nix` |
| ~~Bitwarden extension~~ | ~~addons.mozilla.org~~ | ~~.xpi via Firefox policy~~ | **gone 2026-08-23 with Firefox.** The Chrome extension replaces it and is a Ring 3 item only |
| way-secure (added 2026-08-29) | git.sr.ht/~whynothugo | source build (`fetchgit`) | rev + hash in `confinement/_way-secure-package.nix` |

Flake inputs beyond nixpkgs — GitHub source, locked to exact revisions in `flake.lock`,
all `follows`-pinned to the one nixpkgs: `flake-parts`, `import-tree`, `home-manager`,
`plasma-manager`, `sops-nix`. Nix-community ecosystem, effectively registry-adjacent.
_Amended 2026-09-04: the root inputs are now `disko`, `flake-parts`, `home-manager`,
`import-tree`, `lanzaboote`, `nixpak`, `sops-nix`. `plasma-manager` is gone; `disko`,
`lanzaboote` and `nixpak` are new, and none of the three is in `trustedInputs`, so a bump
to any of them takes the 30-day lane._

Removed from this ring 2026-08-23, records kept as options in their subsystems:

- **TMOG** (tmog.org AppImage, proprietary) — cost and stability, see
  `subsystems/monitoring/2026-08-22_monitoring-stack.md`.
- **Buzz** (Block's GitHub .deb) — removed outright.
- **herdr** (own flake, `v0.8.2`) — see `subsystems/terminal/2026-08-21_terminal-stack.md`.

Update path for this ring: nothing automatic and nothing loud. Each is a hand-edited
version + hash bump, and a stale pin looks identical to a current one. This is the
deliberate trade: silence over surprise.

## Ring 3: live self-updating channels (no pinning at all)

Code that changes under the running system with no hash, no review gate, and no record
in this repo. This is the highest-risk ring and the one Nix cannot see:

| Channel | What updates | Cadence |
|---|---|---|
| Steam | Valve's runtime + every installed game, into `~/.local/share/Steam` | continuous, vendor-controlled |
| ~~Firefox extensions~~ | ~~Bitwarden (the only user extension)~~ | **gone 2026-08-23**, browser removed |
| Brave extensions (Chrome removed 2026-08-25; row updated 2026-09-04) | whatever Brave Sync restores into the profile; `brave.nix` declares none (`subsystems/browsers/2026-08-25_brave-settings.md`) | Chrome Web Store, automatic |
| Obsidian community plugins | 67 plugins from GitHub | on prompt, effectively continuous |
| Immich ML models | model weights at first use | on demand |

The sandboxing plan (`containment/2026-08-16_app-sandboxing-plan.md`) is aimed at exactly
this ring: what cannot be pinned or reviewed gets confined instead.

## The revisit, at the next Airlock upgrade

Recorded per operator note of 2026-08-23: these are open questions for when updates
resume and Airlock next grows.

1. Should Ring 2 fetches go through Airlock review like flake inputs do — a bump
   producing a candidate branch and a report, instead of a silent hand edit?
2. Can Airlock at least *watch* Ring 3 (extension lists, plugin manifests, Steam
   runtime version) so changes there land in a report even if nothing gates them?
3. Re-arm `autoPull` (`modules/hosts/nixos-scepter.nix`), and reconsider the trusted-inputs
   list now that herdr — the one input that motivated the unknown-input quarantine
   comment — is gone.
