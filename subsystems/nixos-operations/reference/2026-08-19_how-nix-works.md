# 2026-08-19_how-nix-works.md: the mechanism, the ecosystem, and how to check either

_Snapshot: 2026-08-19. Status: **reference, written to be re-read**. Every number below was
measured on this machine or queried live on the date in the heading; the mechanism does not
change, the measurements will. Subject: `base/nix.nix` (GC and dedup policy), `flake.nix`
(which channel we follow), and the five hand-packaged modules listed near the end._

_Amended 2026-09-04: the store and generation figures in section 4 (418 generations,
80,874 paths, 87 GB) predate the 2026-09-03 root reinstall, which wiped the store and the
history; 15 generations live. Of the five hand-packaged modules, `ai/buzz.nix` is deleted._

This is the **how Nix works** document, written to self-educate as we go. It sits in
`reference/`, which holds durable explanations of how something behaves — this one for Nix
itself, `direnv-gc-roots` for what keeps a pinned toolchain alive. Beside it, `plans/` holds
designs for what we build here, starting with NixOS Manager. The split is by what a document
*is*, not by subject: **explains live behaviour → `reference/`, proposes work → `plans/`.**

## 1. Three names that are not the same thing

| Name | What it is |
|---|---|
| **Nix** | The tool: a package manager, a build system, and a small language. Runs on Ubuntu or macOS. Not an operating system. |
| **Nixpkgs** | One Git repo of build recipes. **134,973 packages** and **23,997 config options** on unstable. Where packaging work happens. |
| **NixOS** | The Linux distribution you get when those config options describe a whole machine. |

Engine, content, distribution. "Is Nix an operating system?" — no. NixOS is.

## 2. The one mechanism

**A package's name is a hash of everything that went into building it.** Nix builds in a
sandbox and writes the result to `/nix/store/<hash>-name-version`, where the hash covers the
source, the compiler, every dependency, the build script and the flags. Change any input
anywhere in the tree and you get a different hash, so a different directory. Nothing is
installed to a shared location and nothing is modified in place.

Everything else in this document is a consequence of that sentence.

- **Version conflicts stop being possible.** There is no `/usr/lib` to fight over. This store
  currently holds openssl 3.6.2 and 3.6.3 side by side, and glibc 2.42-61 and 2.42-67.
- **A whole system is one store path.** Booting an older generation means pointing at a
  different path.
- **The hash is the cache key.** `cache.nixos.org` is asked "do you have the output for this
  exact hash?" Download it or build it — identical bits either way.
- **Config drift disappears.** State is a function of the config, not of the sequence of
  commands ever run on the box.

## 3. A store path is one package; a generation is a list of pointers

A store path is **one build of one package**, fetched or built once, never changed. A
generation is not a copy of anything — it is a set of references to store paths. Two
consecutive generations, measured:

```
generation 415:  3,100 store paths in its closure
generation 417:  3,100 store paths in its closure
shared by both:  3,072
new in 417:         28   (noctalia-shell-4.7.7, noctalia-qs-0.0.12, unit-polkit.service, …)
```

**Closure** means a package plus everything it depends on, transitively. The current system's
closure is 3,100 paths totalling **39.3 GiB** — but that is the sum of path *sizes*, most of
them shared with other generations. It is not 39 GiB of additional disk.

## 4. Disk: what the store actually costs

```
/nix/store on disk:                 87 GB
same store, hardlinks counted:     128 GB   →  dedup is saving 41 GB
store paths:                    80,874
generations:                       418      (generation 1 dated 2026-06-17)
filesystem:                    412 G used of 915 G  (48%)
```

418 generations fit in 87 GB. Naively they would need roughly 15 TB. Two mechanisms get that:

1. **Store paths shared between generations** — structural, automatic, not a setting.
2. **Identical files hardlinked across different store paths** — that *is* a setting,
   `nix.settings.auto-optimise-store = true` in `base/nix.nix`. It is live: the dedup index
   `/nix/store/.links` holds 890,428 entries and is written on every build. The 87-vs-128 GB
   gap above is what it saves.

**Caveat carried from that module's comment:** `auto-optimise-store` dedupes paths only *as
they are added*. Anything already in the store when it was enabled needs a one-time
`sudo nix-store --optimise`. Whether that ever ran here is unverified. The command is
idempotent and prints what it reclaimed, so running it is the check.

## 5. Garbage collection posture here

Weekly, automatic, and **generation-preserving on purpose**: `base/nix.nix` sets
`nix.gc.options = ""`, so collection frees only store paths that no generation references
(build leftovers, fetched sources, dead `./result` roots). No bootable generation is ever
removed by a timer. Pruning generations is a deliberate manual act.

Ages at the time of writing: **77 older than 30 days, 160 between 7 and 30 days, 166 in the
last 7.** The boot menu caps at 40 entries (`base/boot.nix`) but every generation stays on
disk.

Pruning is the only real lever on store size — sharing is already maximal. It is also the
only operation here that loses something, since those generations are the rollback targets.
At 48% full it is not worth spending them.

## 6. What a rebuild actually does

**Evaluate.** Nix runs the config as a program. Options and packages combine into a build
plan — a graph of "to make this, build that first". Nothing compiles yet. The output is a
single answer: one store path naming the whole system.

**Realise.** For each path in the plan: already in the store? Nothing to do. In
`cache.nixos.org`? Download it. Otherwise build it locally. This is why most rebuilds are
fast — generation 417 needed 28 paths it did not already have.

**Activate.** Swap the symlinks and tell systemd what changed. Visible in that 28-path list:
`unit-polkit.service` and `X-Restart-Triggers-polkit` appeared because polkit's config
differed, so activation restarted exactly that service and left the rest alone.

## 7. Hydra, and why rebuilds are downloads

Hydra is the project's build farm. For each batch of commits it compiles thousands of
packages from source and runs the NixOS test suite in VMs (does the installer work, does
sshd come up). A channel branch only advances to a commit once a defined set of those jobs
succeeds — that is what "the channel passed" means.

The lag is visible: on 2026-08-19 nixpkgs master's tip was 23:48 that day while the
`nixos-unstable` branch tip was 2026-08-18 16:33. That day is Hydra working.

The larger consequence is the binary cache. Everything Hydra builds is uploaded to
`cache.nixos.org`, which is why the expensive things arrive pre-built. Queried against paths
in this store:

```
200  thunderbird-153.0.1              Hydra built it, we downloaded it
200  tailscale-1.98.5                 same
200  mesa-26.1.6                      same
404  nixos-system-nixos-2026-08-19…   nobody else has this config
404  unit-restic-verify-hdd1.timer    same
```

Upstream software comes from the farm; the config-specific parts are built here, and there
are only a couple dozen of those per rebuild.

## 8. Which channel this machine follows

`flake.nix` follows **`nixos-unstable`**, not the stable release. "Unstable" is misleading:
it is a rolling channel gated on the Hydra run above, not a beta. The `26.11` in generation
names is the release it is heading toward.

Branch tips on 2026-08-19, all advancing:

```
nixos-unstable        2026-08-18      nixos-26.05 (stable)   2026-08-19
nixos-unstable-small  2026-08-19      nixos-25.11            2026-06-30  ← scheduled EOL
nixpkgs-unstable      2026-08-19
```

The trade: security fixes in days rather than weeks, at the cost of occasionally taking a
breaking change. Rollback being a symlink swap is what makes that trade reasonable.

## 9. Why a package from another distro does not just work

A Debian `.deb` or Fedora `.rpm` is a **pre-compiled binary** with library locations baked in
— it expects `/usr/lib/x86_64-linux-gnu/libssl.so.3` to exist. NixOS has no `/usr/lib`. The
binary starts, looks for a file that is not there, and dies.

A nixpkgs package is not a binary. It is a **recipe**, often thirty lines: where the source
is, what it depends on *by nixpkgs name*, how to build it. Recipes reference each other and
the tree is built and tested as one consistent set, which is why it is a single repo rather
than a mix of distros' output.

Foreign software still runs, three ways:

- **Unpack and rewrite the paths.** `autoPatchelfHook` rewrites a binary's baked-in library
  search paths to point into `/nix/store`. This is exactly what the hand-packaged modules
  below do. It works and it is manual, per package, forever.
- **Formats that carry their own libraries** — Flatpak, AppImage, Docker/Podman containers.
  These work as-is because they ship a copy of everything they need.
- **Write a real recipe** and, optionally, upstream it to nixpkgs.

The constraint is not political or licensing. It is that most Linux packages hardcode a
filesystem layout NixOS deliberately does not have — the same "nothing is shared" that buys
the guarantees in section 2.

## 10. Who maintains nixpkgs, and the August 2026 governance change

**Nobody on a committee merges packages.** Nixpkgs is a public GitHub repo: a contributor
opens a PR adding or updating a recipe, someone with commit rights merges it. Most of it is
routine version bumps, a large share automated — `R. Ryantm` watches upstream release feeds,
bumps the version and hash, and opens the PR unattended. A sample of the last 100 commits to
master: 34 from one maintainer working a Python batch, 14 from `nixpkgs-ci[bot]`, 7 from
`R. Ryantm`.

**What happened on 2026-08-07:** the **Nixpkgs core team** — two people, @alyssais and
@emilazy — dissolved itself in [NixOS/org#277](https://github.com/NixOS/org/pull/277),
merged. Stated reasons: the role was incompatible with doing technical work, it cost them
their health, and they describe the Steering Committee as micromanaging teams below it with
chronically poor communication and no instinct for the delegation the constitution assumes. A
call for replacements drew one applicant. Responsibilities revert to the Steering Committee.

**What that team was not:** the people merging packages. It owned nixpkgs-wide *technical
policy* — packaging conventions, tree-wide changes, settling cross-cutting disputes. The
Steering Committee, which still operates, governs the project: teams, commit rights, the RFC
process, moderation, infrastructure, the Foundation.

**Measured throughput after the disbandment**, on 2026-08-19:

```
commits to master, last 7 days:   4,151
PRs merged, last 7 days:          2,529
PRs merged, last 30 days:         8,967
open PRs:                        11,411
weekly commit series, 8 weeks:    4044 3834 4408 3962 4008 4156 3888 4063
```

Flat, with no dip around 08-07. Every channel advanced. The conclusion for us: this is a
governance layer thinning, not a maintenance layer stopping. **The risk it creates is slower
policy decisions and lost senior review capacity, which would surface months later on hard
packages — not packages ceasing to update.** It is worth watching and it is the second
governance body to fold; a commit count will not show it.

## 11. What is actually stale here (snapshot, 2026-08-19)

Two layers. Almost everything comes from nixpkgs, so its currency is just `flake.lock`; five
files hand-pin an upstream source and are where real rot lives.

**Inputs.** `flake.lock` last moved 2026-08-08. nixpkgs pinned at 2026-08-05, **9,032 commits
behind** unstable HEAD. home-manager 2026-08-06, plasma-manager 08-03, flake-parts 08-01,
import-tree 07-17, sops-nix 07-04. One `nix flake update` closes all of it.

**Hand pins**, worst first:

| Module | Pinned | Upstream | Note |
|---|---|---|---|
| `ai/grok-bot.nix` | 0.16.0 | 0.18.0 | **Source URL is dead.** See below. |
| `ai/claude/_claude-desktop-package.nix` | 1.26832.0 | 1.32885.1 | `.deb` still fetches |
| `ai/buzz.nix` | 0.5.7 (08-07) | 0.5.17 (08-18) | 10 releases in 11 days |
| `ai/grok-build.nix` | 1.0.0 (08-07) | 1.0.5 (08-16) | 1.0.7 on the alpha tag |
| `desktop/niri/noctalia-keybind-cheatsheet.nix` | `3ec1f1b` (07-04) | `ea21cb6` (07-22) | 7 commits; upstream quiet |

**grok-bot is broken, not merely old.** xAI moved the download path from
`sand/stable/<commit>/linux/x64/` to `grokbot/stable/<platform>/<version>/`. The pinned URL
returns 403, and so does every Linux path probed under the new scheme, while a macOS `.dmg`
on that scheme returns 200 — so the CDN is fine and the object is simply gone. The new
download map in the vendor's page lists macOS and Windows only. It builds today only because
the `.deb` is already in this store; a GC or a fresh machine breaks it. The bump recipe in
that file's own header no longer matches the site.

**Not our lag:** `noctalia-shell` is 4.7.7, which matches nixpkgs unstable exactly. But 4.7.7
shipped 2026-05-13 and upstream has been on the v5.0.0-beta line since 2026-07-02. Our
noctalia patches are pinned to a three-month-old release by nixpkgs, not by us.

## 12. How to check any of this yourself

Read-only unless marked. These are the commands behind every number above.

**This machine**

```sh
readlink -f /run/current-system                  # the store path that is this system
nix path-info -Sh /run/current-system            # its closure size
nix-store -qR /run/current-system | wc -l        # paths in its closure
ls /nix/var/nix/profiles/ | grep -c system-      # generation count
du -sh --exclude=.links /nix/store               # real disk (hardlinks counted once)
du -shl --exclude=.links /nix/store              # what it would be without dedup
ls /nix/store/.links | wc -l                     # dedup index entries
df -h /                                          # the filesystem
```

**What changed between two generations**

```sh
nix-store -qR /nix/var/nix/profiles/system-415-link | sort -u > /tmp/a
nix-store -qR /nix/var/nix/profiles/system-417-link | sort -u > /tmp/b
comm -12 /tmp/a /tmp/b | wc -l                   # shared
comm -13 /tmp/a /tmp/b | sed 's|/nix/store/[a-z0-9]*-||'   # new in the later one
```

**Is a path in the binary cache**

```sh
h=$(basename "$(readlink -f /run/current-system)" | cut -d- -f1)
curl -s -o /dev/null -w '%{http_code}\n' "https://cache.nixos.org/$h.narinfo"   # 200 = cached
```

**Channels and upstream**

```sh
curl -s https://channels.nixos.org/nixos-unstable/git-revision   # what the channel points at
gh api "repos/NixOS/nixpkgs/commits?sha=nixos-unstable&per_page=1" --jq '.[0].commit.committer.date'
gh api "repos/NixOS/nixpkgs/commits?path=pkgs/by-name/ni/niri&per_page=1" \
  --jq '.[0].commit.committer.date + "  " + (.commit.message|split("\n")[0])'
gh api -X GET search/issues -f q='repo:NixOS/nixpkgs is:pr is:merged merged:>2026-08-12' --jq '.total_count'
```

Package and option counts come from the `mcp-nixos` tool (`action: stats`), which queries
search.nixos.org live and is more current than any local index.

**Mutating, both deliberate**

```sh
sudo nix-store --optimise                        # one-time backfill of the hardlink dedup
sudo nix-collect-garbage --delete-older-than 30d # DESTROYS generations; nothing else does
```
