# 2026-08-27_noctalia-v5-migration.md: Noctalia v5, a rewrite the customizations do not survive

_Snapshot: 2026-08-27, amended 2026-08-28 on teardown, 2026-09-03 (section at the end) and
2026-09-04 (inline). Status: EVALUATED, HELD. Nothing in this repo ever changed and the live
session is untouched, still `noctalia-shell` 4.7.7 from
nixpkgs. v5.0.0 built clean from upstream's own flake, ran under a nested niri beside the live
session, and kept its state entirely off the live shell's files (proven, not assumed). The
finding that governs every decision below: v5 is not a new version of the shell we patch, it is
a different program that happens to wear the same name. **Decided 2026-08-28: hold on 4.7.7
until upstream cuts a stable v5 tag. The harness has been removed from the machine and one
shell runs here again.**_

## What v5 actually is

Noctalia v4 is a Quickshell configuration: QML source, shipped as a package, which is why
this repo can reach into it with eleven patch files and three `substituteInPlace` calls and
bend it into the desktop the user wanted.

Noctalia v5 is a native C++23 Wayland shell. `meson.build` declares
`project('noctalia', ['c', 'cpp'], version: '5.0.0')`; it renders directly on Wayland and
OpenGL ES with no Qt and no GTK; `third_party/` vendors fzy, luau, material_color_utilities
and wuffs. There is not one `.qml` file in the tree. The upstream repository moved from
`noctalia-dev/noctalia-shell` to `noctalia-dev/noctalia` at the same time, which is the
clearest signal the project itself gives that this is a different thing.

This is not a version bump with a migration guide. Every customization in this repo that
works by editing Noctalia's source is editing source that no longer exists in any form.

## Why this is not optional forever

v4.7.7 (2026-05-13) is the last v4 release upstream will ever cut. Development moved entirely
to v5 on 2026-07-02 with v5.0.0-beta1, and as of 2026-08-20 the tree is at v5.0.0-beta.9 with
no announced date for a stable v5. nixpkgs still carries `noctalia-shell` at 4.7.x and will
carry it unchanged until someone removes it.

So the live desktop sits on a branch that receives no fixes and no features. Every further
patch written against 4.7.7 is work with a known expiry. That is the reason to look at v5 now
rather than when a stable tag lands: not to switch, but to stop accumulating.

## What the migration costs

**Thirteen modules patch `noctalia-shell` source.** Eleven through `.patch` files applied in an
overlay, three through `substituteInPlace` (two modules use only the latter, one uses it
alongside a bus monitor). None of them rebase — the target files are gone.

| Module | Patches | What it buys today |
|---|---|---|
| `noctalia-lane-rename/` | `Bar/Extras/WorkspacePill.qml`, `Bar/Widgets/Workspace.qml` | right-click rename and drag-reorder on the lane pills |
| `noctalia-tray-order/` | `Bar/Widgets/Tray.qml` | drag to reorder tray icons, order stored in this repo |
| `noctalia-tray-group/` | `Bar/Widgets/Tray.qml` | tray capsule padded so the icons read as one group |
| `noctalia-bar-glyphs/` | `Bar/Extras/BarPillHorizontal.qml`, `Bar/Widgets/Tray.qml` | glyphs back at their pre-compact size |
| `noctalia-media-sessions/` | `Panels/Media/MediaPlayerPanel.qml` | the multi-player session row under the stock card |
| `noctalia-lock-clock/` | `LockScreen/LockScreenHeader.qml`, `LockScreenPanel.qml` | lock clock floated left in the bar's time format |
| `noctalia-toast-align/` | `Notification/Notification.qml` | toasts aligned to the window grid at niri's 16px gap |
| `noctalia-session-menu/` | two Settings tabs | the hibernate rows that settings alone cannot reach |
| `switcher-cycle/` | `Panels/Launcher/LauncherCore.qml`, `Providers/WindowsProvider.qml` | launcher session cycling |
| `hide-spare-lane/` | `Bar/Widgets/Workspace.qml` | the trailing empty lane hidden from the bar pills |
| `noctalia-smart-paste.nix` | `Services/ClipboardService.qml` | paste routed per focused window instead of hardcoded wtype |
| `noctalia-sticky-notifications.nix` | `Services/System/NotificationService.qml` | a notification tier that waits for a hand, chosen by pattern |
| `notification-jump/` | `Services/System/NotificationService.qml` | clicking a toast jumps to its sender across workspaces |

Two of these are only half-lost. `hide-spare-lane/` also patches niri itself
(`src/layout/monitor.rs`) and that half is unaffected; so is `notification-jump/`'s D-Bus
monitor, which was deliberately built as a bus monitor rather than a patch. Every niri and
Quickshell Rust/C++ patch in the repo is untouched by this migration — the loss is confined
to what edits Noctalia's own source.

**`niri-desktops/` must be rewritten in Luau.** This is the larger cost. The plugin is a
Quickshell QML plugin and it owns the workspace model this desktop is built on: workspaces
versus lanes, the overview rows, per-display workspace sets, recovery, the quick switcher.
`config.kdl` routes most of its interesting binds through
`noctalia-shell ipc call plugin:sc-niri-desktops` — launcher, clipboard, quick switcher,
window menu, cycle-same-app, new/rename/close lane, `switchTo` for every workspace digit. In a
v5 session all of that is dead until it is ported. v5's plugin API is Luau
(`src/scripting/luau_host.cpp`, API 23 as of beta.8) with bar widgets, desktop widgets,
launcher providers, panels and context menus — a real target, but a rewrite in another
language, not a port.

`noctalia-keybind-cheatsheet/` is in the same position: it patches a QML plugin
(`keybind-cheatsheet/Panel.qml`) through `applyPatches` rather than the overlay, but it is a
Noctalia plugin all the same.

**Thirty-seven files reference `~/.config/noctalia`.** Most write settings into v4's
`settings.json` and re-target to TOML mechanically. Two couplings are less obvious and worth
naming now:

- The five Quickshell apps (nixos-manager, device-manager, disk-manager, security-manager,
  workspace-layout) read Noctalia's `colors.json` from that directory in their `Theme.qml`
  to stay in tone with the bar. Those apps are otherwise indifferent to which shell is
  running; their theming is not. _Amended 2026-09-04: one app since 2026-08-29, System
  Settings, whose `system-settings/app/Theme.qml` is the single reader._
- Home Manager places `apps-group` and `tray` into that directory as out-of-store symlinks,
  so v4 and v5 want the same path for different content. _Amended 2026-09-04: only `tray`
  now; `noctalia-apps-group` was deleted with the consolidation._

## What the migration buys

**Performance, structurally.** No QML engine, no Qt, no per-panel scene graph. Unmeasured
here and deliberately not claimed as a number until it is.

**A config model that stops fighting Nix.** This is the one that matters most, because it
retires a failure this repo has hit repeatedly (see `noctalia-settings-clobber`: the v4 shell
saves its in-memory settings on shutdown, over whatever was declared). v5 splits the two
directions completely:

- `configDir()` (`src/util/file_utils.h:373`) resolves `NOCTALIA_CONFIG_HOME`, then
  `XDG_CONFIG_HOME`, then `$HOME/.config`, and appends `/noctalia`. Config is
  `config.toml`, hot-reloaded through inotify.
- `stateDir()` (`src/util/file_utils.h:389`) resolves `NOCTALIA_STATE_HOME`, then
  `XDG_STATE_HOME`, then `$HOME/.local/state`, and appends `/noctalia`.
  `ConfigService` (`src/config/config_service.cpp:557`) puts `settings.toml`, `state.toml`
  and `.setup-complete` there.

Changes made in the Settings UI land in the *state* tree as overrides. The declarative
`config.toml` is never written back to. The shell also indexes where every key came from
(`config_origins.h`) and reports config errors with source locations. A Nix-generated
read-only `config.toml` is finally the natural shape rather than something to defend.

Those two environment variables are also what make a side-by-side evaluation possible at all,
since v4 already occupies `~/.config/noctalia/`.

**A versioned plugin API instead of patching someone else's source.** Whatever `niri-desktops/`
costs to rewrite, it stops being a patch that has to be rebased on every upstream bump.

**First-class niri support.** `src/compositors/` carries a `niri/` backend alongside sway,
hyprland, dwl, labwc, mango, kde, triad, umbriel and `ext_workspace`. v5's own config has
niri-specific keys (`niri_overview_type_to_launch_enabled`).

**Some patched behavior may now be stock.** beta.9 added taskbar drag-to-reorder for pinned
apps, and beta.8 added per-capsule spacing overrides and glyph hiding, which overlap
`noctalia-tray-order/`, `noctalia-tray-group/` and `noctalia-bar-glyphs/`. Establishing which
of the thirteen have stock equivalents is the whole point of the evaluation below, and no
claim about it belongs here until that has been run.

## The evaluation harness

Built 2026-08-27, deliberately outside the repo — everything below was scratchpad, not config,
and none of it was ever committed. Torn down 2026-08-28; see Teardown below. Recorded here in
the past tense because the harness no longer exists, not because it failed.

- **Package.** `nix build github:noctalia-dev/noctalia#default` at rev
  `518c47c84c080953788c9c4abfa0716dc2315120`, producing
  `/nix/store/wxc640hff2q4rw4l3f0hw4jsjpf9zma3-noctalia-5.0.0`. Clean build, no cache hits for
  the shell itself, `mainProgram = "noctalia"`. Upstream's flake also exposes `nixosModules`,
  `homeModules` and `hjemModules`, so the eventual wiring does not have to be hand-rolled.
- **Session.** A nested niri (`niri -c <scratch config>`) running as an ordinary window, with
  v5 as its shell. Chosen over `cage`, which is not installed here and which would show the
  bar with no windows or workspaces to integrate with — the niri integration is the part
  worth testing.
- **Inner modifier is Ctrl+Alt.** The outer niri grabs every chord it binds before the nested
  window sees it, and it owns Mod+\*, Alt+Tab and Alt+Grave. Ctrl+Alt is free there.
  _Amended 2026-09-15: the outer niri released Alt+Grave and took Ctrl+Grave and
  Ctrl+Shift+Grave for dictation instead. Ctrl+Alt is still free._
- **State isolation** through `NOCTALIA_CONFIG_HOME` and `NOCTALIA_STATE_HOME` pointed at the
  scratch directory, so v5 never reads or writes the files the live 4.7.7 bar depends on.
- **Where it runs.** Workspace `3 - Noctalia V5` on the LG (DP-3), created for this and empty
  otherwise.

## What the harness has shown

First run 2026-08-27 05:26. v5 starts, draws and stays up: its layer surfaces enumerate as
`noctalia-wallpaper` (Background), `noctalia-bar-default` (Top), `noctalia-panel` and
`noctalia-panel-click-shield` (Overlay). The inner output was matched to the LG's own
geometry, 2560x1440 logical at scale 1.5, so the UI renders at the size it would have on
this display rather than at 1x on a 4K panel.

**The state split holds, tested rather than assumed.** v5 wrote `settings.toml`,
`state.toml`, `.setup-complete`, `clipboard/index.enc` and `community-templates/catalog.json`
into the scratch state tree. The live 4.7.7 `~/.config/noctalia/settings.json` kept its
pre-run timestamp throughout and `~/.local/state/noctalia/` was never created. Two shells a
major version apart coexist on one machine without touching each other, which is what makes
a side-by-side migration possible at all.

**The evaluation runs over IPC, not screenshots.** `noctalia msg` carries a wide verb set
(bars, dock, desktop and lockscreen widgets, clipboard, colour schemes, brightness,
bluetooth, caffeine, config-reload) and `noctalia config` validates and replays a config.
Reading that surface against the 548-line `example.toml` answers "is this patch stock now"
better than looking at pixels, and it disturbs nothing on the display the nested window sits
beside. That is the instrument for the first open question below.

**One defect worth carrying forward.** v5's icon resolver finds none of the icon themes this
session uses. It walks the XDG data dirs for `Papirus-Dark`, `breeze-dark`, `breeze` and
`hicolor` and reports every one missing, on every start. On NixOS an icon theme reaches an
app through package share directories rather than a user-wide install, so a v5 module will
have to put them on its search path explicitly. Cosmetic in the harness; not cosmetic in a
real session.

**A tooling caveat, not a v5 finding.** Placing the nested window taught this repo something
about itself: `wslayout window send` into a workspace with no lanes yet parks the window on
that workspace's anchor, on the off-screen parking output, where `wslayout show` does not
list it. That is by design, the anchor seed converts at switch-in, but
`wslayout desktop new --for-window` is the verb that gives something visible immediately.
Written up in `modules/features/ai/claude/skills/niri-control/SKILL.md`, since it is a
desktop tooling fact rather than a shell migration one.

## Teardown, 2026-08-28

The harness is gone. Removed in order: the v5 shell process, then the nested niri hosting it;
the stale `wayland-2` socket, its lock, the nested compositor's IPC socket, and v5's own
`noctalia-wayland-2.lock`; the `nix build` out-link, which was the only GC root holding the
build; the scratch config and state trees; and the v5 flake's own eval cache. `nix-store
--delete` then took `noctalia-5.0.0`, its `.drv` and its fetched source, freeing 58.6 MiB.
Nothing v5 remains in the store — `nix-store --gc --print-dead` finds no v5 path even among
garbage, only v4 service derivations from old generations — nor in `~/.config`,
`~/.local/share`, `~/.cache`, `/run/user/1000`, or any systemd unit. Nothing can restart it
either: no unit, no niri bind, no profile entry, no flake registry pin. 4.7.7 came through
running and untouched, `NRestarts=0`.

That runtime lock is worth naming, because the first sweep missed it. `/home` and `/tmp` came
back clean and the machine looked done; the lock sits in `/run/user/1000`, which is neither.
A shell that names its lock after the display it claimed puts that file outside every path the
`NOCTALIA_*_HOME` variables redirect, so the env vars are not a list of where to look when
cleaning up after one.

Two caches keep a trace, both left deliberately. `fetcher-cache-v4.sqlite` holds the upstream
commit hash and its timestamp, and it is one shared database for every flake this machine has
ever fetched — a rev string is not worth degrading that. The 40 MB nixpkgs eval cache contains
the string `noctalia-5.0.0-beta.7` because **nixpkgs itself now carries that attribute**; that
one was never ours, and it is the useful surprise from the teardown: nixpkgs has begun packaging
v5 independently of anything done here, so a future migration may not need upstream's flake at
all.

**What the isolation actually was, stated precisely.** The state split held through shutdown as
well as during the run — v4's `settings.json` kept its pre-run mtime while the v5 shell exited,
and `~/.local/state/noctalia/` was never created. But `NOCTALIA_CONFIG_HOME` and
`NOCTALIA_STATE_HOME` only redirect where the program writes *its own* files. They are not a
sandbox, and nothing here should be read as claiming they are. v5 ran as uid 1000 under
`systemd --user`, unconfined, with the same reach into this home directory as any program the
user starts: never as root, with no setuid bit, no file capabilities, and no system-level
install. The nesting is weaker protection than it first looks: v5 was a client of the *nested*
compositor, so what it saw and drove was that compositor's surfaces and input rather than the
live session's — but nothing prevented it from connecting to the outer one. `wayland-1`'s
socket sits in the same runtime directory, `srwxr-xr-x` and owned by the same uid, reachable by
any process this user starts. **"Did not", not "could not", is the honest form of every
sentence in this paragraph.** There was no boundary here, only a program that stayed where it
was pointed.

Nothing indicates it did anything but behave. Every file written during the run window traces to
the live v4 shell, to Brave, or to the GL cache, and `~/.cache/noctalia/` — a path the two
versions would have shared, since the env vars do not cover a cache dir — holds no v5-shaped
file. The exposure was the ordinary one for building from a project's own flake rather than
through nixpkgs review: upstream's build scripts ran as the user.

## Open, in the order it needs answering

1. **Which of the thirteen patches are stock in v5?** Requires driving the running beta, not
   reading release notes. Everything else depends on the answer.
2. **What does `niri-desktops/` become?** The workspace/lane model is this desktop's
   defining feature and the largest single item in the migration. Whether Luau's API can
   express per-display sets, recovery and the overview rows is unknown and is the question
   that decides whether the migration is months or weeks.
3. **What happens to the five Quickshell apps' theming** when `colors.json` is no longer
   written by the bar. _Amended 2026-09-04: one app, one `Theme.qml` (System Settings)._
4. **Does a v5 session graduate to a greeter entry?** `desktop/options.nix` already has
   `extraSessions` (built for the KWin colour evaluation, currently `enum [ "plasma" ]`,
   default empty, which is why only `niri.desktop` is installed). Widening it is the natural
   home for a real v5 session — but a greeter entry nobody picks is only another thing to
   keep building, so it waits until the session is drivable. _Amended 2026-09-04:
   `extraSessions` is gone; it went with the single-desktop change (298d027) the same day
   this record was written, so a v5 entry would need the option re-added, not widened._
5. **When to cut over.** Not before a stable v5 tag, and not before the answers above.

## What has NOT been decided

Whether to migrate at all. The case for is that v4 is finished and every new patch against it
is disposable. The case against is thirteen customizations and a workspace engine that would
have to be rebuilt against a beta with no stable date. Nothing in this repo commits either way
yet, and the evaluation exists to make that choice on evidence rather than on release notes.

## What has been decided, 2026-08-28

**Hold on 4.7.7 until upstream cuts a stable v5 tag.** This is not a decision to migrate or to
refuse to; that stays open above. It is a decision about *when* to spend the effort. Rebuilding
thirteen customizations and the workspace engine against a moving beta means paying twice, once
now and again when the plugin API settles, and beta.9 has no announced stable date to pay
against. The evaluation answered the question it was built for — v5 is a different program and
the migration is real work — and that answer keeps.

Running a single shell is part of the decision, not a side effect of it. Two Noctalias coexisted
on this machine only because of env-var state redirection, which is a convention held by hand
rather than a boundary enforced by anything.

The five open questions above are all cheaper to answer against a stable release than against
beta.9, which is the other half of the reason to wait.

## Amendment 2026-09-03: what the reinstall showed was never declared

The root reinstall started the shell on an empty home. Every sync service above ran and
every value it owns came back identical; what did not come back had only ever been clicked
into Noctalia's UI: the bar's transparency, the Lane widget's place in the left cluster,
and the absence of the ActiveWindow title. All three are declared now:
`noctalia-bar-background.nix` (separate bar opacity, 0) and the left head plus a retired
list in `noctalia-bar-order.nix`. The lanes themselves are the niri-desktops plugin's own
state file (`subsystems/recovery/2026-08-18_desktop-scaffold-restore.md`), still undeclared.
