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
| GPU | Dual: NVIDIA RTX 5080 (Blackwell, `10de:2c02`, display here) + AMD Granite Ridge iGPU (`1002:13c0`, idle). NVIDIA open modules, driver 595.80, `my.hardware.nvidia.enable` |
| Disk | single NVMe, `ext4` root and `vfat` `/boot` |
| Boot | `systemd-boot` (UEFI), **no** LUKS/secure-boot yet |
| Profile | `workstation` (`my.profiles.workstation.enable`): desktop + GUI apps + full dev |
| Desktop | niri (scrollable-tiling Wayland compositor) + Noctalia shell, via greetd + tuigreet; KDE Plasma 6 (config via `plasma-manager`, SDDM) and GNOME (GDM) also selectable via `my.desktop.environment`. PipeWire audio |
| Power | `my.power.performance.enable` + `my.power.preventIdle.enable`: always high-performance profile, never auto-suspend/blank/lock from inactivity |
| Peripherals | Bluetooth (`my.hardware.bluetooth.enable`) + Logitech/Solaar (`my.hardware.logitech.enable`) for the MX Master mouse |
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

```
~/nixos/
├── flake.nix                  # Thin entrypoint: inputs + flake-parts mkFlake + import-tree
├── flake.lock
├── nix_init.sh                # bootstrap: regen hardware scan, rebuild (keep)
├── README.md                  # this file (architecture, conventions, agent + Claude guide)
├── docs/                      # supplementary writeups, plus backups/, security/, srgb/ subfolders.
│                              #   See §11 for the full annotated list (single source, so this line stays true).
├── .githooks/                 # versioned git hooks: pre-commit gitleaks secret gate (armed per-repo by dev/git.nix core.hooksPath)
├── .sops.yaml                 # sops rules: age PUBLIC key that encrypts secrets/ (private key: on-machine + Bitwarden, never here)
├── secrets/                   # sops-encrypted secrets, committed as ciphertext (safe by design; see security/sops.nix)
│   └── secrets.yaml           # backup-layer credentials (restic/rclone/B2); edit with `sops secrets/secrets.yaml`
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
│   │   ├── profiles/          # profiles.nix: my.profiles.* -> my.roles.* (the host knob)
│   │   ├── base/              # system baseline: nix, boot, locale, networking, users, earlyoom.nix (last-resort OOM kill at ~4% with desktop notification; ram-alert warns first), fstrim.nix (weekly SSD TRIM), zram.nix (compressed RAM swap, memoryPercent 50) (merge into modules.nixos.base) + generations.nix (boot-menu labels, own modules.nixos.generations)
│   │   ├── home_manager/      # home_manager.nix: HM baseline (stateVersion, self-management)
│   │   ├── desktop/           # options.nix, fonts.nix, gtk.nix (niri-gated GTK theme + icons, since niri has no DE to theme GTK apps), thunar.nix (GUI file manager, nixos-class via programs.thunar + gvfs/tumbler since it needs system daemons; desktop furniture filling the DE gap niri leaves, so it lives here not in an app-genre folder), wallpaper/ (desktop-neutral: my.desktop.wallpaper + bundled image); per-DE subfolders:
│   │   │   ├── gnome/         #   gnome.nix (GDM/GNOME) + gnome-dconf.nix (session: theme, idle, night light) + gnome-background.nix (wallpaper)
│   │   │   ├── kde/           #   plasma.nix (SDDM/Plasma) + plasma-config.nix (session, plasma-manager)
│   │   │   └── niri/          #   niri.nix (programs.niri + greetd/tuigreet) + niri-xwayland.nix (installs xwayland-satellite, which niri >= 25.05 spawns on demand and sets DISPLAY for; the X11 path for X11-only apps like Steam, everything else stays native Wayland) + niri-session.nix (HM: Noctalia shell, swaybg wallpaper floor, polkit agent, and oneshots that push my.desktop.wallpaper and my.desktop.niri.colorScheme into Noctalia over IPC so the repo drives the wallpaper, both layers, and the colour scheme, all as user services) + noctalia-colorschemes.nix (HM: ships custom Noctalia colour schemes via xdg.configFile: Gunmetal, the host's current scheme, transparent gunmetal with a goldenrod active workspace, and Catppuccin-Blue, a Mocha-with-blue-accent variant) + niri-nightlight.nix (HM: provides wlsunset as Noctalia's night-light backend and merges a constant-3100K forced night light into Noctalia's settings on login, niri's f.lux/Night-Light equivalent) + niri-dock.nix (HM: keeps Noctalia's default auto-hide dock disabled, same jq-merge login-oneshot pattern as the night light; the bar and launcher already cover its job, so the bottom-edge reveal read as a surprise pop-up) + niri-clipboard.nix (HM: cliphist + wl-clipboard, the backend for Noctalia's built-in clipboard-history popup, a Maccy equivalent) + niri-screencapture.nix (HM: CleanShot-style capture stack bound to the Caps/Hyper key 1-5 in config.kdl: region-to-clipboard, region OCR to clipboard, region/whole-screen into the satty editor (save, no clipboard), and a gpu-screen-recorder start/stop toggle; grim+slurp+satty+tesseract, plus kooha as the GUI recorder) + niri-colorpicker/ (niri-colorpicker.nix beside its eyedropper patch, foldered per §6.2: patched Eyedropper on Caps+E as the ColorSlurp equivalent; the patch adds a built-in zoom-loupe picker (one output frame via wlr-screencopy, portal fallback) and a --pick flag that ends on the clipboard, since niri's portal PickColor is a hotkey-less bare crosshair) + niri-keybind-cheatsheet.nix (HM: ships the third-party Noctalia keybind-cheatsheet plugin, pinned via fetchFromGitHub, symlinked into ~/.config/noctalia/plugins/; it parses config.kdl into a sectioned searchable shortcut guide, driven by the // #"Category" header comments in the binds{} block; a login oneshot (same jq-merge pattern as niri-nightlight.nix) enables the plugin in plugins.json and pins its bar widget immediately before the Launcher rocket in whichever cluster the rocket lives (since the 08-09-26 bar rearrangement the tail of the right cluster is SystemMonitor, cheatsheet, Launcher, Clock; the active-window pill was removed and the desktops pill + Workspace pills open the bar on the far left), so both are reproducible instead of a manual GUI step) + noctalia-lane-rename/ (noctalia-lane-rename.nix beside its workspace-rename-menu.patch, foldered per §6.2: my.desktop.niri.laneRename patches the stock Noctalia Workspace widget so a lane can be named in place — right-click a pill and it becomes the text field with no menu in between, the same gesture as right-clicking a desktop pill in the overview strip, showing "&lt;index&gt; - &lt;name&gt;" and widening as you type (Enter or click-away commits, Escape cancels; grouped showApplications mode keeps its "Rename workspace" context-menu item instead, since its container right-click is a menu surface in its own right); the widget reads the niri-desktops plugin instance out of PluginService and mirrors its exclusive-grab capture editor, and the plugin owns the rest (rejection of desk:* names and duplicates, a 32-char cap, migration of its name-keyed bookkeeping) so a lane rename never corrupts desktop membership; the pill label comes from the plugin rather than labelMode, since the plugin's desk:1·2 plumbing names must never reach the bar — unnamed lanes show the bare index, and named lanes, like any named niri workspace, persist while empty) + niri-desktops/ (niri-desktops.nix beside its plugin/ QML, foldered per §6.2: first-party Noctalia plugin giving macOS-Spaces-style desktops with hard isolation, managed at runtime in plugin settings (seeded 1-3, anchors recreated at login, no-anchor bootstrap infers desktops from lane names; config.kdl declares no workspaces); the monitor holds only the active desktop's lanes while every other desktop's lanes are parked on the invisible vkms Virtual-1 output (kernel module loaded here, nixos class), which hides them from niri's per-output overview and workspace binds; the plugin reconciles membership by workspace name, remembers each desktop's last-focused lane and lane order, answers the #"Desktops" keybinds over Noctalia IPC (switchTo 1-9/next/prev/moveWindowTo 1-9/addDesktop/renameDesktop/removeDesktop/closeDesktop), flashes an OSD-style toast with the desktop name after each switch, shows a clickable switcher strip under the top bar while the overview is open (left-click switches, right-click renames inline, middle-click closes the desktop's windows and removes any desktop once emptied, switching away first if it is active and always keeping the last one; display names live in plugin settings, the desk:* anchors stay immutable), labels every lane in that overview with an "&lt;index&gt; - &lt;name&gt;" pill above its top-left corner in the bar pills' own colours; the bar and the overview share two pill UNITS rather than resembling each other — a desktop pill is the bar capsule, a workspace pill is that capsule times the stock Workspace widget's pillSize (read out of its settings, so the bar's own slider moves the overview labels with it), both applied via desktopUnit()/workspaceUnit() in the plugin (selected lane goldenrod, the rest white, crossfading as the selection scrolls; left-click selects, right-click renames in place) — placed by transcribing niri's overview layout math (workspaces_render_geo: zoom 0.5, gap 10% of the view height, strip centred on the FULL output, which is why the overlay uses exclusionMode Ignore), a compositor-internals coupling that drifts silently on a niri bump and is called out in the plugin's overviewZoom block, and ships a bar widget with the active desktop's name pinned just before the Workspace pills (click = overview, scroll = switch desktop, right-click = rename the current desktop in place, an editor overlaid exactly on the pill since the bar surface takes no keyboard; Enter or click-away commits, Escape cancels) plus a launcher provider (">dwin") that scopes every window-search surface to the current desktop: the switcher on Alt+Tab (the single switcher chord, macOS Cmd+Tab style), and plain launcher searches too (the oneshot disables the built-in global window rows; type ">win" for the global list), and a desktop-scoped macOS Cmd+backtick on Mod+Grave that cycles the focused app's windows compositor-side; the desktop chords live on Super+Alt (digits switch, Shift+digits move a window, N adds a desktop at runtime and switches to it, remembered in settings and recreated at login), and while the overview is open bare Tab / Shift+Tab cycle desktops with the overview staying up (a 1x1 overlay holds the exclusive keyboard grab only for the overview's lifetime, since niri has no overview-scoped binds; Esc is re-dispatched as close-overview); plugin files are out-of-store symlinks (per file, so Noctalia can write its settings.json into the real plugin dir) and QML edits go live on shell restart, plus the same jq-merge enable-and-place oneshot as the cheatsheet) + backup-status/ (backup-status.nix beside its plugin/ QML, foldered per §6.2: first-party Noctalia plugin putting ambient backup health in the bar as a right-cluster capsule (second slot: the placement oneshots run in a deterministic airlock -> backup-status -> privacy-indicator chain, added 08-09-26, so the order is always privacy dot, backup, airlock): restic last-run age + rclone media mount state polled from systemd every 60s, a single cloud icon whose glyph and color carry the worst state, dimmed "off" while the backup layer is scaffolded-disabled, tooltip with the full three signals, click opens the Backrest dashboard (services/backrest.nix); same per-file out-of-store symlinks and jq-merge enable-and-place oneshot as niri-desktops/) + config.kdl (out-of-store symlink, hot-reloaded; binds grouped under // #"Category" section headers the cheatsheet reads) + srgb-clamp/ (niri-srgb-clamp.nix beside its niri-srgb-clamp.patch data file, foldered per §6.2: the desktop-wide sRGB gamut clamp that patches niri to program the KMS color pipeline, DEGAMMA_LUT -> CTM -> GAMMA_LUT with the sRGB re-encode composed into the night-light ramp; RESUMED/enabled 2026-08-07 with runtime probe modes via ~/.config/niri/srgb-clamp-mode, plus a login oneshot (HM) that off/on-cycles each physical output to re-arm scanout, because some boots come up with every color prop stored but inert at scanout and only a real modeset revives them, see docs/srgb/srgb-color-management-results_07-05-26.md §11)
│   │   ├── input/             # keyboard/input remapping, deliberately OUTSIDE desktop/: these work at the evdev layer below any compositor, so a CLI-only host can opt in (keyd remaps function on the raw console). caps-hyper.nix (my.input.capsHyper: Caps Lock -> Hyper = Ctrl+Alt+Shift+Super, via keyd, the declarative Karabiner "Hyper key") + mac-keys.nix (my.input.macKeys: app-aware xremap, Caps->Hyper PLUS macOS-style Super copy/paste, supersedes capsHyper) + input-remapper.nix (my.input.inputRemapper: GUI key remapper, Karabiner-style scratchpad) + wev.nix (Wayland key-event viewer, the Karabiner-EventViewer equivalent; graphical-role gated)
│   │   ├── power/             # options.nix + performance.nix, idle.nix (my.power.* policy)
│   │   ├── audio/             # pipewire.nix + mic-denoise.nix (RNNoise filter-chain: virtual denoised mic source, used by voxtype dictation)
│   │   ├── printing/          # printing.nix
│   │   ├── dev/               # zed.nix, git.nix (git+gh, and the includeIf that arms ../.githooks for this repo), lazygit.nix, nix-ld.nix (real /lib64 loader shim so runtime-downloaded generic-Linux binaries run, e.g. Buzz's managed Node.js for its Claude Code agent; nixos-class, cli role), envfs.nix (nix-ld's companion: FUSE /bin + /usr/bin resolving hard-coded FHS paths like Buzz's /bin/zsh-else-/bin/bash install shell from PATH; nixos-class, cli role); shell/ (the shell stack: zsh.nix, ghostty.nix, shell-tools.nix + p10k.zsh, shell_background/ images)
│   │   ├── browsers/          # firefox.nix + chrome.nix (google-chrome + Bitwarden force-install policy)
│   │   ├── passwords/         # credential vaults: bitwarden.nix (desktop vault app, Wayland-wrapped like tradingview, + bw CLI; autofill/passkeys stay in the chrome.nix extension) + keepassxc.nix (the migration target)
│   │   ├── comms/             # discord.nix + thunderbird.nix (mail + calendar client: Gmail account and Google Calendar CalDAV declared via HM accounts.*, OAuth tokens app-managed per §6.3)
│   │   ├── media/             # vlc.nix (playback, graphical role) + calibre.nix (e-book library via programs.calibre, graphical role) + yt-dlp.nix (media downloader CLI via programs.yt-dlp, cli role: paths ~/Downloads, embed-metadata, no-mtime)
│   │   ├── notes/             # obsidian.nix (knowledge base)
│   │   ├── gaming/            # steam.nix (my.gaming.steam: programs.steam, which brings 32-bit graphics + gamepad udev + the FHS env, plus Proton-GE in extraCompatPackages and protontricks; host-toggle not role-derived, since not every workstation games; the X11-only client rides niri-xwayland.nix)
│   │   ├── gamedev/           # game-making toolchain, one independent tool per file (§6.2): options.nix declares my.gamedev.enable (host toggle, like gaming/; HM files read it via osConfig with an `or false` default per §5.4) + godot.nix (engine/editor; rides unstable, so a serious project should also pin its own in a per-project dev shell, §8) + aseprite.nix (pixel-art editor, unfree source-build) + tiled.nix (tile-map editor) + blender.nix (3D suite, for the pre-rendered-sprite workflow and future 3D)
│   │   ├── trading/           # trading tools, one tool per file (§6.2): options.nix declares my.trading.enable (host toggle, like gamedev/; HM files read it via osConfig with an `or false` default per §5.4) + jvm.nix (my.trading.jvm + jvmEnv: the Zulu 21 launch contract shared by the install4j brokerage apps; INSTALL4J_JAVA_HOME_OVERRIDE is the one hook that outranks IBKR's bundled half-working JRE) + tradingview.nix (wrapped to force Electron's Wayland backend; predates xwayland-satellite and native Wayland renders crisper anyway) + thinkorswim.nix, tws.nix, ibgateway.nix (install-on-first-run wrappers: the broker's installer owns the self-updating app in $HOME, the config owns the JVM contract and the wrapper-routed desktop entries)
│   │   ├── production/        # media production toolchain, one tool per file (§6.2): options.nix declares my.production.enable (host toggle, like gamedev/) + resolve.nix (DaVinci Resolve video editor, the pro pick for this CUDA host, plus ffmpeg as its transcode companion since the free Linux tier lacks H.264/AAC; a Studio license would lift that, swap to davinci-resolve-studio) + audacity.nix (audio editor) + gimp.nix (raster/Photoshop-analog image editor; pixel art stays in gamedev/aseprite.nix) + krita.nix (digital painting: concept/promo/capsule art) + inkscape.nix (vector: logos, wordmarks, UI mockups) + lmms.nix (FL-style DAW, general composition) + furnace.nix (chiptune tracker, the retro counterpart to lmms) + obs-studio.nix (streaming/overlay recording; quick captures stay on the niri stack)
│   │   ├── ai/                # buzz.nix (Block's Buzz team chat with its Claude Code agent, an AI tool rather than plain comms: autoPatchelf'd from the upstream .deb against nixpkgs WebKitGTK since it is not in nixpkgs yet; WebKit forced to shared-memory rendering for the NVIDIA driver), claude/ (claude-code.nix (incl. declared MCP servers: fastmail hosted mail/calendar/contacts, OAuth consent per machine; mcp-nixos, local option/package lookup so module edits stop hallucinating names, §7.2) + claude-desktop.nix (official Linux beta, graphical role; .deb repackaged in _claude-desktop-package.nix (underscore: callPackage function, not a module, so import-tree skips it) with autoPatchelf + forced-wayland wrap, login via gnome-keyring; version bumps are manual, recipe in the file) + CLAUDE.md + SOUL.md (voice/persona file; pulled in by an @-import inside CLAUDE.md by absolute repo path, not linked by the module) + skills/ (one out-of-store symlink per skill into ~/.claude/skills/, a real dir so HM's per-plugin links can sit beside them; add/remove needs a rebuild, edits are live) and scripts/ (out-of-store symlinked)), voxtype/ (voxtype.nix + config.toml + 3 patches + sounds/ (custom cue theme, OpenWhispr's ding recreated + a descending release counterpart): local push-to-talk dictation, Parakeet TDT on CPU with model punctuation stripped so punctuation is spoken, evdev hold-to-talk on Left Ctrl, dotool/ydotool injection, RNNoise mic via audio/mic-denoise.nix, other-audio ducking to 25% while recording (voxtype-duck watcher on the state file), middle-mouse hold-0.25s as a second PTT trigger (middle-mouse-ptt.py))
│   │   ├── network/           # tailscale.nix, mosh.nix, syncthing.nix
│   │   ├── services/          # self-hosted server apps: immich.nix (photo server via the native services.immich module: media at /srv/immich, binds all interfaces but LAN firewall stays closed so reachability is localhost + tailnet, declarative date-folder storage template + nightly DB dumps; admin system-settings UI is read-only while settings are declared) + restic.nix (my.services.restic: Tier 1 backups to B2, documents hourly + home nightly, separate repo paths so jobs never share a lock, monthly read-data verify timers; excludes ~/media, load-bearing) + rclone-media.nix (my.services.rcloneMedia: Tier 2 cloud-first media, rclone crypt mount of the B2 media bucket at ~/media as a user service, VFS cache, plus a login oneshot appending a Thunar sidebar bookmark and cloud emblem for ~/media, merge-only so GTK's bookmarks file stays app-managed per §6.3; cross-layer per §5.3; both landed 08-08-26 scaffolded-disabled pending B2 credentials, see docs/backups/backup-encryption-plan_08-08-26.md) + backrest.nix (my.services.backrest: Backrest web dashboard for the restic repos at localhost:9898, socket-activated on demand with 10-minute idle spin-down, viewer/restore only, scheduling stays declarative in restic.nix; cross-layer per §5.3, repo connections app-managed per §6.3)
│   │   ├── virtualization/    # libvirt.nix, podman.nix
│   │   ├── hardware/          # nvidia.nix, bluetooth.nix, logitech.nix (my.hardware.*.enable)
│   │   ├── monitoring/        # one tool per file (§6.2): btop.nix (all-in-one, via programs.btop) + nvtop.nix (per-process GPU) + lm-sensors.nix (temps/fans, also btop's backend) + bandwhich.nix (per-process network) + gdu.nix (disk-usage TUI); all cli-role. Plus the graphical-role pair: ram-alert.nix (HM: minutely low-memory notification at 10% with 10-min cooldown, the human layer above base/earlyoom.nix) and filelight.nix (sunburst disk-usage GUI, gdu's graphical sibling)
│   │   ├── security/          # sops.nix (my.security.sops: sops-nix backbone, standalone age key at ~/.config/sops/age/, decrypts secrets/ to /run/secrets; landed 08-08-26 ahead of disko per docs/backups/backup-encryption-plan_08-08-26.md) + endpoint-security Part 1 (my.security.*, landed 08-08-26, all in safe starting states, see docs/security/endpoint-security-plan_08-08-26.md): hardening.nix (free sysctl/kernelParam/module-blacklist hardening, Phase 1), store-verify.nix (weekly nix-store content-verify timer + HM dotfile symlink-drift check, cross-layer, Phase 1), supply-chain.nix (nixos: mkForce-pinned cache trust anchor + accept-flake-config=false; HM: npm/pnpm ignore-scripts; cross-layer, Phase 2), opensnitch.nix (nixos daemon fail-open + a precedence allow-loopback rule so localhost never prompts; my.security.opensnitch.mode = prompt|log-only, host runs log-only so the HM opensnitch-ui user service does not autostart (no popups; launch on demand); ProcMonitorMethod=proc, ebpf is the live tune-up; cross-layer, Phase 3), osquery.nix (scheduled persistence-surface queries, differential logging, Phase 4), auditd.nix (trimmed execve + persistence-watch flight recorder + LAUREL enriched-JSON via my.security.auditd.laurel, wired behind an overlay that fixes laurel's linux-7.1 bindgen break, Phase 4; since 08-09-26 the operator user gets a read ACL on /var/log/laurel — laurel read-users + tmpfiles a+/A+ rules — so the Airlock console's audit surface works without sudo, within the accepted user≈root posture), persistence.nix (Objective-See ports: HM systemd.user.path instant-alert units (BlockBlock), narrowed to non-HM-churned surfaces ~/.config/autostart + ~/.local/bin so rebuilds don't false-fire, + persistence-report CLI declared-vs-undeclared (KnockKnock); Phase 4), privacy-indicator/ (the OverSight port foldered per §6.2: privacy-indicator.nix ships the verified privacy-status backend as a system package (mic via PipeWire running-stream state minus RNNoise plumbing, camera via held /dev/video* fd) + a Noctalia plugin, out-of-store symlinked, that shows an icon-only mic/camera dot in the bar (no app name in the bar, decided 08-09-26; the click-detail popup names the app and since when), reacting near-instantly via a persistent pw-mon event trigger (2s poll stays as camera fallback) and pinned leftmost of the right cluster (last in the deterministic placement chain); niri only, Phase 4), usbguard.nix (my.security.usbguard.mode observe|block-soak|block graduated USB allowlist, generated hash rules embedded, starts observe, Phase 5) + airlock/ (update security plan Part 2, my.security.airlock, landed 08-09-26, see docs/security/update-security-plan_08-08-26.md: the Airlock update pipeline, foldered per §6.2: airlock.sh is the CLI (pull/status/report/apply/rollback/discard/firmware-apply) building weekly update candidates on updates/<date> branches in throwaway worktrees (build-not-switch, closure GC-rooted under ~/.cache/airlock), nvd + diff-closures + nix-diff manifest, sbomnix/vulnxscan CVE scan with delta vs the running system, headless `claude -p` triage verdict per candidate, per-input quarantine clocks from /etc/airlock/config.json enforced at apply (7d trusted inputs, 30d unknown, --expedite with report + typed confirm), merge+switch as the only accept, fwupd as the separate firmware door; airlock.nix declares the options + weekly HM pull timer; plugin/ is the Noctalia review widget (bar capsule state + candidates panel with Run-updates/Report/Apply/Open-console); since 08-09-26 Airlock also names the WHOLE security suite and the CLI carries the suite surface (suite.sh + main.sh composed after airlock.sh): `airlock overview/events --json` (whole-posture snapshot + merged journal/LAUREL security record, every collector degrading honestly per surface), `airlock config get/set` (the curated declarative toggles — opensnitch.mode, usbguard.mode, quarantine.trustedDays — one-line host-config edits gated by diff + tty confirm + switch + commit), and `airlock gui` opening console/ (the Airlock console: a standalone Quickshell window, one page per surface (Overview/Updates/Events/Network/USB/Audit/Persistence/Integrity/Privacy/Vault), sidebar health dots, all data via `airlock overview/events --json` on a 30s timer, all actions spawning the CLI (gated ones in ghostty; face-not-brain rule), themed live from Noctalia's colors.json tokens; whole-dir out-of-store symlink at ~/.config/quickshell/airlock-console, pkgs.quickshell + an xdg desktop entry ride the HM side, launched by `airlock gui`, the desktop entry, or the bar capsule)); (planned) luks/lanzaboote (§7 boot chain)
│   │   └── storage/           # (planned) disko profiles, impermanence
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
  `nixos-generate-config` (see `nix_init.sh`). These live under **`hardware/`, outside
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
2. On the new machine, generate its hardware scan (or just run `bash ~/nixos/nix_init.sh`,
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

1. **Open with a header comment** of one to three lines, stating *what concern this
   file owns* and any non-obvious *why*. Look at the existing files for the house
   style:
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

**Maintenance rule:** a comment that no longer matches the code is a **bug**; fix it
in the same edit that changes the code. Stale documentation is worse than none. When
you add a staged feature (disko/sops/etc.), document *why it's disabled* and *what
enabling it depends on*, right at the toggle.

**Keep this README and `docs/` in sync with the repo (required).** The README is the
source of truth; treat updating it as part of the change, not an afterthought. In the
**same commit** that changes the repo, update every place that now disagrees with reality:

- **Structural changes** (a new flake output, a new feature area or concern folder, a
  moved/renamed/deleted file, a new `my.*` option, a new convention, a new command) **must**
  be reflected in the affected sections: the §4 layout tree, the relevant §5 mechanics, §9
  commands, §11 deep-dive list, and any `docs/` writeup that describes that area. The
  standalone `homeConfigurations` work (§5.4) is the worked example: it touched §4, §5.4, §9,
  and the architecture page, all in one pass.
- **Smaller changes** still get a doc touch wherever they affect anything documented (an
  option name, a path, a command, a default).
- A README or `docs/` page that no longer matches the repo is a **bug**, the same as a
  stale comment. If a change genuinely affects nothing documented, that is fine; do not
  invent documentation, just keep what exists true.

The goal: a reader (or agent) can open any single file and understand what it does,
why it exists, and what they must not break, without reading the whole tree.

### 6.2 File and folder layout

Folder structure is documentation (import-tree ignores nesting), so make it say what
the code is.

- **Name folders by concern, not by module class.** `audio/`, `desktop/`, `dev/`,
  `comms/`, `ai/`. Do not create class-named buckets like `home/` or `nixos/`; the class
  lives in each file's `flake.modules.<class>` declaration, not in the path.
- **Keep the two baselines separate.** System baseline lives in `base/` (boot, locale,
  networking, nix, users, all merging into `modules.nixos.base`). The Home Manager
  baseline (state version, self-management) lives in `home_manager/`, not in `base/`.
- **Group a module with its data files in a folder, and put the module file inside it.**
  A feature that ships data (a CLAUDE.md, a theme, a script) gets a folder holding both,
  and the module references the data by relative path. Examples:
  `ai/claude/claude-code.nix` beside `ai/claude/CLAUDE.md` (`context = ./CLAUDE.md`),
  and `home_manager/home_manager.nix`. Name the module file for the folder or the tool,
  never `default.nix` (that is a reserved entry-point name, §4).
- **Single-concern files may be flat or foldered.** A lone module with no data files can
  sit as `concern/<tool>.nix`. Once it grows companion files, give it a folder.
- **One tool per file when the tools are independent; group only a genuine single concern.**
  A bare list of standalone tools that share no configuration gets one file each, named for
  the tool. The genre folders are the model (`browsers/`, `comms/`, `production/`: one
  independent tool per file), and `monitoring/` follows it (`btop.nix`, `nvtop.nix`,
  `lm-sensors.nix`, `bandwhich.nix`, one independent TUI apiece). The old catch-all
  `apps/` bucket is retired (08-08-26): a new GUI app starts in the genre folder it
  belongs to (`browsers/`, `passwords/`, `comms/`, `media/`, `notes/`, ...), creating a
  new genre folder if none fits. Do not recreate a miscellaneous bucket. Group several tools into one file *only* when they form one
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
`CLAUDE.md`, plus the `skills/` and `scripts/` dirs as out-of-store symlinks
(`modules/features/ai/claude/`); leave the user's `settings.json`, session state, history,
caches, and `.credentials.json` alone. What we fix declaratively (the statusline, plus the
policy bits `includeCoAuthoredBy = false` and `skipDangerousModePermissionPrompt = true`) goes
in Claude Code's system *managed-settings* policy file (`/etc/claude-code/managed-settings.json`
via `environment.etc`), not the user's `settings.json`: managed settings *merge* and override
only the keys they define, so those are pinned while theme/model/permissions stay app-managed
and live. That is the general escape hatch for "declare the settings that should never drift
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
   (restic + rclone, `docs/backups/backup-encryption-plan_08-08-26.md`) needs credentials
   *before* the step 3 disk wipe, and the key guarding the backups must survive that
   reinstall (a host-key-derived key would not).
5. **LUKS and TPM**, then **lanzaboote** (secure boot). One at a time, *verifying boot
   between each*. Keep a USB rescue stick handy.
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

**Dev UX:** `direnv` with `nix-direnv`; `perSystem` devShells per project; LSP via
`nixd`; lint via `statix` and `deadnix`; format via `nixfmt`; inspect with `nvd`,
`nix-diff`, and `nix-tree`.

**Avoid:** `flake-utils` (superseded here by `flake-parts` and `import-tree`); manual
import wiring; per-host config duplication.

---

## 9. Everyday commands

```bash
# Rebuild this machine (passwordless for simmeringc):
sudo nixos-rebuild switch --flake ~/nixos#nixos

# Bootstrap / re-bootstrap (regenerates hardware/<hostname>.nix if missing):
bash ~/nixos/nix_init.sh

# Update inputs, the reviewed way (Airlock, security plan Part 2; a weekly user timer
# runs `pull` unattended, so normally only status/report/apply are manual):
airlock pull      # candidate branch: flake update + build (not switch) + scan + triage
airlock status    # quarantine clocks and verdicts
airlock report    # read the committed candidate review
airlock apply     # merge gate: fresh rescan, merge, switch (the only accept)

# Update inputs, the raw way. This BYPASSES the Airlock quarantine/review pipeline;
# reserve it for emergencies (see docs/security/update-security-plan_08-08-26.md):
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
   make stale in the same edit. Undocumented code is an incomplete edit.
5. Respect the staged build order in §7. Do not enable disko/sops/luks/lanzaboote/
   impermanence speculatively; each is a deliberate, verified step.
6. Verify with `nix flake check` and a `nixos-rebuild build` before claiming success;
   report failures with their output.
7. Never edit a host's `hardware/<host>.nix` scan by hand or bump `stateVersion`.
8. **Update this README and `docs/` in the same commit** whenever the change touches
   anything they describe, especially structural changes (§6.1). Stale docs are bugs.
9. **Scan the staged diff for secrets before committing (§6).** Never commit tokens, keys,
   passwords, or credentials: the store is world-readable and this repo is public.

---

## 11. Sources and references

### In-repo deep dives (`docs/`)

Supplementary, not load-bearing; this README is the source of truth.

- `docs/architecture_06-21-26.html`: rendered architecture overview.
- `docs/dendritic_migration_06-21-26.html`: the migration writeup (inline `configuration.nix` to dendritic).
- `docs/profiling_before_after_06-21-26.html`: build/eval profiling around the refactor.
- `docs/implementation-review_07-05-26.html`: rendered review of what landed Jul 4-5, 2026 (niri session/screencapture, srgb work, and related).
- `docs/recommendations_06-21-26.md`: advisory backlog of apps/features/security to consider, plus §8 architecture/process recommendations from the 08-07-26 repo audit (not committed work).
- `docs/backups/backup-encryption-plan_08-08-26.md`: the committed backup/sync/encryption design (two-tier restic + rclone-crypt to B2, phased execution ending in LUKS); §7's order gets amended when its Phase 1 lands.
- `docs/security/endpoint-security-plan_08-08-26.md`: part 1 of the security plan: the committed endpoint-security design (threat-model-first: recovery over detection, free kernel hardening, OpenSnitch visibility, supply-chain hygiene, osquery/auditd detection; skips AV and fleet tools on the record). Amends the backup plan's B2 key/retention design (append-only keys, keep-within, off-machine prune).
- `docs/security/update-security-plan_08-08-26.md`: part 2 of the security plan: the update lifecycle (weekly candidate branch, build-not-switch, nix-diff recipe review, sbomnix/vulnxscan scanning, an agent pass against every candidate, 7-day per-input quarantine with a security expedite lane; generations and git are the native last-known-good). Commits to building "Airlock" (working name): the pipeline CLI plus tray-icon GUI for reviewing and applying updates. IMPLEMENTED 08-09-26 (U1-U4): `modules/features/security/airlock/`, enabled on this host as `my.security.airlock`.
- `docs/future-considerations.md`: living list of architecture/organization questions to revisit (e.g. single-app vs workflow file granularity), with current thinking captured; not committed work.
- `docs/niri-layout-experiments_06-22-26.md`: how-to for niri tabbed columns (the `toggle-column-tabbed-display` action, currently unbound since `Mod+W` was reassigned to close-window) and `layout {}` tuning (tab indicator, gaps, borders); sample config to hot-reload and try.
- `docs/srgb/srgb-color-management_06-22-26.md`: design/decision doc for the wide-gamut sRGB clamp (theory, panel measurements, the three candidate tracks, the §8 matrix).
- `docs/srgb/srgb-color-management-results_07-05-26.md`: results/retrospective and handoff for the clamp (phases 0-2, what was verified live, why it is parked, how to resume).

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
