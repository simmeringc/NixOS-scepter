# 2026-06-21_recommendations.md: apps and features to consider

_Snapshot: 2026-06-21._

> A working backlog of apps, tooling, and hardening to consider for this machine
> (graphical dev daily driver: AMD CPU, RTX 5080, GNOME on Wayland). This is advice,
> not committed work. The staged build order in `2026-08-19_staged-rollout.md` (sops, disko, LUKS,
> lanzaboote, impermanence) was the actual roadmap, now landed (impermanence declined
> 2026-09-04); this file is the menu we draw from.

## How this maps to the paradigm

Everything here slots into the existing structure (see `README.md` and
`modules/features/profiles/profiles.nix`):

- **Role-gated capabilities.** Generic things that come with a profile. GUI apps gate on
  `my.roles.graphical`; CLI tooling gates on `my.roles.cli`. Features read the role
  (NixOS class via `config.my.roles.*`, Home Manager via `osConfig.my.roles.*`).
- **Per-host explicit toggles.** Hardware/services that vary per machine regardless of
  profile (`my.hardware.nvidia.enable`, `my.virtualization.*`, `my.network.*`). New
  host-specific services follow this pattern with their own `my.<area>.<name>.enable`.
- **Base / always-on.** System hygiene that every host wants (GC, fstrim, fwupd). Lives
  in `base/` or its own always-on feature, no toggle.
- **Security** belongs under a planned `security/` folder and a `my.security.*`
  namespace.

Items are marked with priority: ⭐⭐ do first, ⭐ do soon, (plain) consider.

Package/option names below are a starting reference and should be verified against the
pinned nixpkgs/home-manager before wiring (option search or the planned `mcp-nixos`).

---

## 1. Infrastructure gaps (a serious daily driver needs these)

| Item | Priority | What / why | Where |
|---|---|---|---|
| Backups (`restic`) | ⭐⭐ | Biggest gap. Syncthing is replication, not backup: it propagates corruption/deletion. `services.restic.backups` gives encrypted, deduplicated, point-in-time snapshots to a local disk and/or offsite (Backblaze B2 or own box over Tailscale). Add to the `2026-08-19_staged-rollout.md` roadmap. | nixos / base |
| OOM protection | ⭐ | `systemd-oomd` or `services.earlyoom`. Without it a runaway build or browser can hard-freeze the desktop. Kills the offender instead of locking you out. | nixos / base |
| Store hygiene | ⭐ | `nix.gc.automatic` (weekly, delete >30d) + `nix.settings.auto-optimise-store`. Currently unset; the store grows unbounded. | base/nix.nix |
| `programs.nix-ld` | ⭐ | Run foreign/prebuilt dynamic binaries (language servers, pip wheels, vendor CLIs). Near-essential on a Nix dev box. | nixos / base |
| `services.fwupd` | ⭐ | Firmware/BIOS updates via LVFS (`fwupdmgr update`). | nixos / base |
| `services.fstrim` | ⭐ | Periodic NVMe TRIM for SSD health/longevity. | nixos / base |

---

## 2. Nix workflow

| Item | Priority | What / why |
|---|---|---|
| `programs.nh` | ⭐ | Better `nixos-rebuild` UX with clean diffs + integrated GC cleaner. `nh os switch`. |
| `nix-output-monitor` (nom) | ⭐ | Turns build output into a readable live tree. Pipe rebuilds through it. |
| Binary caches | ⭐ | Add `nix-community` substituter (and `cuda-maintainers` cachix given the 5080) to `nix.settings`. Stops rebuilding heavy packages from source. Only add caches you trust. |
| `git-hooks.nix` (cachix) | ⭐ | Wire `nixfmt`/`statix`/`deadnix` as a pre-commit hook in the devShell, so the linting we run by hand happens automatically on commit. |
| `comma` + nix-index | | `, somecommand` runs anything once without installing. |

---

## 3. Local AI on the RTX 5080

The GPU sits idle; we are already AI-forward (claude-code, Handy/Whisper).

| Item | Priority | What / why |
|---|---|---|
| `services.ollama` | ⭐ | `acceleration = "cuda"`. Run local LLMs (Llama, Qwen, DeepSeek) on the 5080. Optional Open WebUI front end. Private/offline inference and a local coding-assistant backend. |
| `nvtopPackages.full` | ⭐ | Live GPU monitoring (the `htop` of GPUs). Wanted the moment any GPU workload runs. |
| CUDA support | | `cudaSupport` overlay for ML dev, paired with the CUDA cache above so it is not a source-build marathon. |

---

## 4. Dev toolchain (cli role)

| Item | Priority | What / why |
|---|---|---|
| lazygit | ⭐ | TUI git; highest-ROI dev TUI. |
| distrobox | ⭐ | On the existing Podman: a full Ubuntu/Arch userland when a project assumes a normal distro. The NixOS-dev escape hatch. |
| difftastic or delta | ⭐ | Structural/syntax-aware git diffs. Check whether `git.nix` already has delta first. |
| just | | Per-project task runner that pairs with direnv. |
| btop | ⭐ | System monitor (better than htop). |
| yazi | | Fast TUI file manager with image preview. |
| dust / duf / procs / gping | | Modern sysutils. |
| HTTP/API | | `xh` (or httpie) for CLI; Bruno (FOSS Postman) for GUI. |
| DB clients | | `pgcli` / `usql` (CLI) or DBeaver (GUI), if databases are in scope. |
| k8s / cloud-native | | `k9s`, `dive`, `kubectl` on Podman, only if relevant. |
| Debugging | | `strace`, `lsof`, `sysstat`, `bpftrace` as a small diagnostics feature. |

---

## 5. Desktop ergonomics, and the tiling question

Callback: this whole thread opened asking for sway/niri-style tiling (then on a Mac). We
are on Linux now, so it is actually available. Three options:

- **Tiling on GNOME** ⭐ via the **Forge** or **Pop Shell** extension: i3/sway-like
  auto-tiling inside the current GNOME session. Lowest friction, keeps GNOME's polish.
  Declarable via `gnomeExtensions.*` + `dconf`.
- **niri or Hyprland as an alternate session**: both packaged; keep GNOME default and
  pick a tiling session at the login screen. niri is the scrollable-tiling WM originally
  wanted; it runs natively here. (Hyprland was removed once, see the desktop memory.)
- **Declarative GNOME extensions** ⭐ regardless: **AppIndicator** is near-required
  (Syncthing and Discord expect a system tray GNOME lacks by default). Also Caffeine,
  Vitals, Blur-my-Shell. Manage GNOME settings via `dconf.settings` so the desktop is
  reproducible, not click-configured.

---

## 6. Performance

| Item | Priority | What / why |
|---|---|---|
| Zen kernel | ⭐ | `boot.kernelPackages = linuxPackages_zen`. Noticeably better desktop interactivity under load; ideal for build-while-you-work. (Note: conflicts with the hardened kernel, see security.) |
| `services.ananicy-cpp` | | Auto-prioritizes foreground apps so a heavy compile does not stutter the UI. |
| `zramSwap.enable` | | Compressed RAM swap; cheap insurance under memory pressure. |

---

## 7. Security

The staged roadmap (sops -> disko -> LUKS -> lanzaboote -> impermanence) is the security
backbone. ~~Finishing **LUKS** is the most important single action.~~ LUKS with TPM2 unlock
and lanzaboote landed 2026-09-03; impermanence was declined 2026-09-04. The items below are
the worthwhile additions to that roadmap. Most are `nixos`-class; the audit tools gate on the
`cli` role. Home: a planned `security/` folder + `my.security.*` namespace.

### Highest real-world value

| Item | Priority | What / why |
|---|---|---|
| ~~LUKS full-disk encryption~~ **DONE 2026-09-03** | ⭐⭐ | Landed with the root reinstall: LUKS2 root opened by the TPM at boot, lanzaboote Secure Boot on top (`boot/`, `subsystems/security/boot/2026-09-04_secure-boot-chain.md`). Was step 5 of `2026-08-19_staged-rollout.md`. |
| SSH hardening + tailnet-only sshd | ⭐ | `PasswordAuthentication = false`, `PermitRootLogin = "no"`, key-only. Bind sshd to the Tailscale interface (or use Tailscale SSH) so it is unreachable on the public/LAN side. Removes us from internet SSH scanning, which makes fail2ban unnecessary. |
| ~~sops-nix~~ **DONE 2026-08-08** | ⭐ | Landed: `security/sops.nix`, the declarative-secrets backbone; no secrets in the world-readable Nix store. Was step 4 of `2026-08-19_staged-rollout.md`. |
| restic backups | ⭐ | Also a security control: ransomware/corruption/`rm -rf` recovery. Encrypted, versioned, offsite. (Same as section 1.) |

### Sandboxing untrusted code

| Item | Priority | What / why |
|---|---|---|
| firejail | ⭐ | `programs.firejail` wraps risky apps (Discord, browsers, downloaded binaries) in seccomp + namespace confinement so a compromise cannot freely read `$HOME`. Apply selectively. |
| Flatpak for proprietary apps | | Flatpak apps run sandboxed via portals by default. More contained than a native package for closed-source GUI apps not in nixpkgs. |
| ~~Firefox hardening (arkenfox user.js)~~ | | **Void 2026-08-23**: Firefox removed, Chrome is the only browser (`subsystems/browsers/2026-08-23_chrome-only.md`). The premise stands and now applies to Chrome, which declares one policy (the Bitwarden forcelist) and takes Google's defaults for everything else. |

### Nix-native auditing

| Item | Priority | What / why |
|---|---|---|
| vulnix | ⭐ | Scans the entire system closure against the NVD CVE database and reports which installed packages have known vulnerabilities. Uniquely easy on NixOS; run periodically. |
| lynis | ⭐ | Host hardening audit with a scored report and concrete recommendations. Good one-time baseline and recurring check. |

### Kernel/host hardening (with trade-offs)

| Item | Priority | What / why |
|---|---|---|
| Selective sysctl hardening | ⭐ | The safe subset: `kernel.yama.ptrace_scope = 1`, `kernel.kptr_restrict`, `kernel.dmesg_restrict`, reverse-path filtering. A small `boot.kernel.sysctl` block. |
| doas instead of sudo | | Smaller attack surface than sudo. Can still express the passwordless `nixos-rebuild` rule. Minor but clean. |
| auditd | | `security.auditd` for a forensic trail. Only worth it if the logs will actually be read. |

### Deliberately NOT doing on this box

- **Hardened kernel** (`linuxPackages_hardened`): conflicts with the Zen kernel, hurts
  desktop/CUDA/gaming performance, breaks things. Use the targeted sysctls instead.
- **Disabling unprivileged user namespaces**: would break Podman, distrobox, and Flatpak
  sandboxing.
- **usbguard**: real BadUSB/evil-maid protection but genuinely annoying daily. High-threat
  models only.
- **fail2ban**: moot once SSH is tailnet-only.

### Physical / 2FA (only with the hardware)

- **YubiKey / FIDO2**: `security.pam.u2f` for hardware-key 2FA on login/sudo. Skip without
  a key.

---

## Recommended do-now batch

Low-risk, high-value, no preference calls, integrates cleanly:

restic backups, systemd-oomd/earlyoom, GC + auto-optimise, nix-ld, fwupd, fstrim, nh, nom,
nix-community cache, lazygit, distrobox, btop, nvtop, AppIndicator extension, plus the
low-breakage security set (firejail, vulnix, lynis, sysctl hardening, SSH hardening).

Strategic items worth a real decision: **ollama** (local LLMs on the 5080), a **tiling
option** (Forge extension vs niri session), and **git-hooks pre-commit**.

## Open questions that sharpen the rest

1. **What kind of dev?** (web/backend, systems, ML, cloud/k8s, mobile) decides DB clients,
   k8s tooling, CUDA.
2. **Revisit tiling now that we are on Linux?** If yes, start with the Forge extension
   (reversible, no session change) before committing to a niri session.
3. **Does this machine travel?** If yes, LUKS becomes do-it-now and usbguard is worth
   reconsidering. If stationary on a trusted network, audit tools + sandboxing + SSH
   hardening are the higher-leverage near-term moves.

---

## 8. Architecture and process (added 2026-08-07, from the repo audit)

_Appended 2026-08-07 after a full audit of the module tree against `README.md`. The
audit's verdict was healthy: all 71 module files carry the required header comments,
every `mkOption` has a description, aspect naming and role gating match the dendritic mechanics, and no
deprecated `flake.nixosModules` forms exist. What follows are the process and
documentation improvements it surfaced. Unlike sections 1-7, these are about how the
repo is maintained, not what to install._

### Quick documentation fixes (bugs, not preferences)

| Item | Priority | What / why |
|---|---|---|
| ~~Add `mac-keys.nix` to the README layout tree~~ **DONE 2026-08-08** | ⭐⭐ | Superseded by the input/ carve-out: the file is now `input/mac-keys.nix`, the option `my.input.macKeys.enable`, and the README documents it. |
| Add `"niri"` to the README's illustrative desktop enum | ⭐ | The example enum reads `[ "gnome" "plasma" "headless" ]` while the real option (and the daily desktop) includes `niri`. The example is marked illustrative, but the fix is trivial and the current text hides the interesting reality. |
| Workflow-file headers | ⭐ | The open follow-up from `2026-07-05_future-considerations.md` §1: make `shell-tools`, `niri-screencapture`, `niri-session`, and `niri-clipboard` open with a "capability X, composed of A + B + C" first line, so the workflow-vs-app split is legible without reading the body. Comment hygiene only. |

### ~~Structural: slim the README layout tree~~

**Superseded 2026-08-19.** The tree went the other way: exhaustive, one line per entry,
with three checks in the README that prove it still matches the filesystem, enforced by the
pre-commit hook. The monster per-file paragraphs are gone and drift is caught mechanically
rather than avoided by omission. The original argument follows, kept for the reasoning.

⭐ The mac-keys omission is a symptom, not the disease. The layout tree has grown per-file
paragraph documentation (the niri line is a single entry of roughly 2,000 characters),
duplicating the header comments that the documentation rules already require in every file (and which the
audit confirmed all exist). That duplication is what makes drift likely: every new file
means editing a monster line. Reduce the tree to one short phrase per file (or
folder-level entries only) and let the file headers carry the per-file what and why.
This serves the README's own stated goal ("open any single file and understand it") and
shrinks the README sync burden that produced the drift in the first place.

### Process and automation

| Item | Priority | What / why |
|---|---|---|
| CI on GitHub Actions | ⭐⭐ | The repo is public with no `.github/`. The README mandates `nix fmt`, `statix`, `deadnix`, and `nix flake check` before declaring done, but nothing enforces it, and agents commit and push automatically. A small workflow running the same checks on push catches skipped hygiene mechanically. |
| ~~Secret-scan pre-commit hook~~ **DONE 2026-08-08** | ⭐ | Landed: `.githooks/pre-commit` runs gitleaks on every commit, armed per-repo by `dev/git.nix` (`core.hooksPath` via includeIf). |
| Flake input update cadence | ⭐ | At audit time nixpkgs was about 7.5 weeks old (2026-06-16) on nixos-unstable, home-manager similar. Long gaps on unstable make the eventual jump riskier. Adopt a monthly `nix flake update` + rebuild, or a scheduled job that opens the update as a reviewable diff. |
| ~~Land or annotate step 2 (`mcp-nixos`)~~ **DONE 2026-08-08** | ⭐ | Landed: declared in `ai/claude/claude-code.nix` beside the fastmail server; `2026-08-19_staged-rollout.md` records step 2 as landed. Both servers switched off 2026-09-02. |

### Consider (low priority)

| Item | What / why |
|---|---|
| Parametrize the `mkHost` user | `mkHost` hardcodes `users.simmeringc.imports`. Fine while every machine belongs to the same user; a `user ? "simmeringc"` argument costs two lines now versus a refactor later. Deliberate simplicity is defensible; this records the trade-off. |
| ~~ISO dates in doc filenames~~ **DONE 2026-08-16** | Landed, and wider than this entry proposed: ISO is now the repo-wide rule for every date, in filenames, in prose, and in the generation labels `base/generations.nix` emits. All 20 dated docs renamed with their cross-references. The rule lives in the global `CLAUDE.md`, not just here. |
