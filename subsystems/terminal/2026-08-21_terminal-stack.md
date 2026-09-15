# 2026-08-21_terminal-stack.md: the terminal column, and what survives what

_Snapshot: 2026-08-21. Status: **AMENDED 2026-08-23: HERDR REMOVED.** The multiplexer
layer described below was built, switched live, and then removed from the flake on
2026-08-23 (input, module directory, session hook, keybind comment); ghostty, zsh and the
shell tools remain the live stack. The herdr design is kept below as the record of the
option. Subject: `dev/shell/ghostty.nix`, `dev/shell/zsh.nix`,
`dev/shell/shell-tools.nix`._

## herdr is removed, and remains an option

Removed during system setup by operator decision, consistent with the costs its own
flake-input comment recorded: a fast-moving upstream where every version bump rebuilds a
Rust + Zig toolchain from source, sitting outside the Airlock trusted list so each move
served a 30-day quarantine. Removal touched four places: the flake input (pinned
`v0.8.2`), `dev/shell/herdr/` (module + config), the session-start hook registration in
the agent CLI's managed settings, and a keybind comment in niri's `config.kdl`. To bring
it back, restore those from the removal commit's parent in git history and rebuild; the
design rationale below still holds.

## Why this is one subsystem, and why it is called `terminal`

Four layers stack inside one window and none of them is comprehensible alone: the
emulator draws, the multiplexer holds the processes, the shell runs in a pane, and a
coding agent runs in the shell. A decision at any layer moves work to another one —
turning off ghostty's titlebar is only sane because herdr's sidebar took over what the
titlebar was for.

The name avoids two collisions that already exist here. `shell` is the **desktop** shell
in this repo: Noctalia, quickshell, and the `shell.qml` files under `modules/features/`.
`dev-shell` reads as Nix `devShells`, which `modules/flake/shells.nix` declares and
`direnv` enters per project. `terminal` means one thing.

The code still lives under `modules/features/dev/shell/`. That mismatch is tolerable —
records and modules are indexed separately — but renaming that folder to `dev/terminal/`
would close it (Open).

## The column

| Layer | What it owns | Where |
|---|---|---|
| niri | the window, focus ring, `prefer-no-csd` | `desktop/niri/` |
| ghostty | GPU drawing, font, palette, clipboard, the surrounding window | `dev/shell/ghostty.nix` |
| herdr | PTYs, panes, tabs, workspaces, agent state, persistence | `dev/shell/herdr/` |
| zsh + tools | prompt, history, fzf/zoxide/eza/bat/direnv | `dev/shell/zsh.nix`, `shell-tools.nix` |
| agents | claude, grok, running in a pane | `ai/claude/`, `ai/grok-build.nix` |

ghostty and herdr are not competitors and the overlap between them is one feature,
splitting. herdr vendors `libghostty-vt`, ghostty's own terminal emulation engine, so a
pane inside herdr emulates exactly like the terminal around it.

**Splitting has one owner per context.** Inside herdr, herdr splits. ghostty's
`ctrl+shift+d` / `ctrl+shift+r` stay bound for quick throwaway terminals that never get a
multiplexer. Running both split systems in one window is the only way this gets confusing.

## What survives what

The single most misread thing about a multiplexer. **No process survives a reboot.** A PTY
is a kernel object; it dies with the machine, in herdr exactly as in tmux. What herdr does
across a restart is *reconstruct*, not preserve.

| Case | Processes live | Layout returns | Screen returns | Agent conversation |
|---|---|---|---|---|
| Detach / reattach | yes | yes | yes, live | yes, never stopped |
| Server restart or reboot | **no** | yes | only with pane history | only via native agent restore |
| `update --handoff` | best effort | yes | yes if handoff succeeds | yes if handoff succeeds |

Three consequences worth holding onto:

1. **Detach is the real persistence.** Close the window, drop the ssh link, the work keeps
   running. Nothing to configure.
2. **Reboot restore is a relaunch.** herdr rebuilds workspaces, tabs, panes, cwd and focus
   from `session.json`, then re-runs each agent as `claude --resume <id>` /
   `grok --resume <id>`. A running build or an in-flight tool call is gone.
3. **Restore is triggered by a client attaching**, not at boot. After a reboot you run
   `herdr` and it rebuilds from there. That pairs with `wslayout session restore`
   (`subsystems/recovery/`): wslayout reopens the ghostty window, herdr refills its panes.

`herdr update --handoff`, the one path that keeps processes alive across a server
replacement, is **disabled on Nix installs** by upstream. Not available here; updating
means bumping the flake tag.

## The agent hooks, and why they are not vendored

Native agent restore only works if the agent reports its own session id, which upstream
arranges with a hook script its installer writes into the agent's config directory. That
installer is imperative and would be lost on a reinstall, so both hooks are **extracted
from the pinned herdr binary at build time** instead: `herdr integration install <agent>`
writes its bundled copy into whatever config directory it is handed, so the build hands it
`$out`. Hook and package are then one version by construction, with no vendored copy here
to go stale.

Registration differs per agent, because their config formats differ:

- **Claude Code** — the installer edits `~/.claude/settings.json`, which this repo keeps
  app-managed on purpose. The `SessionStart` entry is declared instead in the managed
  settings written by `ai/claude/claude-code.nix`, which merge over the user's file. Only
  the script is placed by `dev/shell/herdr/herdr.nix`.
- **Grok Build** — grok merges every `hooks/*.json` in its config directory, so herdr
  writes a self-contained registration file and never touches grok's own config. Both
  halves are placed as store symlinks.

Both scripts exit immediately unless `HERDR_ENV` is set, so they cost one process per
session start outside herdr and nothing else. Both need `python3`, which the cli role
already carries.

**`herdr integration status` reads the version marker out of the script and ignores the
surrounding config.** That was the fact that made the declarative route viable, and it was
tested before committing to it: a hook script present with no settings entry still reports
`current`. It is why Nix can own these paths without herdr thinking they are missing.

## The background image, and the one palette entry it costs

_Added 2026-08-27, when the background moved from green to amber. Amended 2026-08-28: the
background is back on green, and the amber run below is what that decision was measured
against._

`dev/shell/ghostty.nix` sets `background-image` from `shell-background/`, which holds four
bakes: `green-terminal.png` and three amber ones. The live choice is
**`green-terminal.png`** at `background-opacity = 0.9`; the amber bakes stay as spares.
Swapping is one filename, and the opacity is a separate dial: it came through the swap at
0.8 and was tuned up to 0.85 and then 0.9 against green on 2026-08-28. 0.85 had been
rejected on sight against amber (cfe0241) — the ground and the opacity are judged as a
pair, so a rejected number does not carry across a change of image.

**The bake numbers run backwards to what the file comment used to claim.** Measured mean
luminance, higher number means DARKER:

| image | mean L | contrast vs `#f5f5f5` text |
|---|---|---|
| `amber-terminal-90.png` | 0.0211 | 13.5:1 |
| `amber-terminal-100.png` | 0.0183 | 14.1:1 |
| `amber-terminal-110.png` | 0.0158 | 14.6:1 |
| **`green-terminal.png`** (live) | **0.0208** | **13.6:1** |

So the amber bakes sat within a hair of green either side of it. Contrast was never the
reason to switch in either direction — every option here is far past any legibility
threshold, and the brightest 5% of each image (the glow patch) still clears 7.4:1.

**What the warm ground cost was hue separation, and it was not evenly spread.** That is why
the amber run was reversed, and the measurement is kept because it is the argument against
reaching for amber again. Against an amber ground at roughly hue 35, the Afterglow-custom
palette split in two:

- **Yellow (`#e5b567`) was 2 degrees off the ground** — the same hue. Red was 36 degrees away
  and green 38. Six of the sixteen entries sat within 45 degrees and lost separation, and
  yellow is the one that matters, because it carries warnings and diff markers. On the green
  ground yellow has 83 degrees.
- **Blue (`#5087ac`) and cyan (`#7dd6cf`) gained**, going from 84 and 55 degrees of
  separation to 169 and 140. Those are paths and strings, the most-read colours on screen,
  so that half of the trade was real.

Green keeps yellow legible and gives up the blue/cyan gain, which is the side of the trade
worth having. **If yellow ever reads muddy on a warm ground, retune it toward hue 60** —
still yellow, clear of the ground — rather than reaching for a different background. The
palette is the adjustable half; the image is a gradient with no text or straight lines in
it, which is also why `background-image-fit = "stretch"` is safe here and would not be for
artwork.

## Config ownership

Three files, three different doors, for three different reasons.

| File | Door | Why |
|---|---|---|
| `~/.config/herdr/config.toml` | out-of-store symlink to the repo | herdr's settings UI rewrites it; a store copy is read-only and would break that |
| `~/.claude/settings.json` | app-managed, untouched | Claude Code rewrites it live; policy goes through managed settings instead |
| `~/.claude/hooks/`, `~/.grok/hooks/` | store symlinks | generated, never hand-edited, and read-only is a feature: herdr's installer cannot clobber them |

The out-of-store symlink has a cost to remember: **an in-app settings change dirties
`~/nixos`** and has to be committed like any other edit, and it may not preserve the
comments in that file.

Settings that are set, and the reasoning:

- `[theme] name = "terminal"` — herdr's chrome reads the host terminal's ANSI palette, so
  ghostty's Afterglow-custom is the only palette on screen instead of two that drift.
- `[experimental] pane_history = false` — left at upstream's default. On, it writes pane
  output to `session-history.json` in plaintext: whatever scrolled past a pane lands on
  disk, tokens and prompts included. **There is no encrypted or redacted middle setting** —
  `herdr --default-config` carries exactly one history key and nothing beside it for
  retention or protection. It also buys less than it appears to: for a pane herdr can
  restore natively it resumes the agent session *instead of* replaying saved history, so
  the plaintext copy would only ever cover plain shell panes, which come back as fresh
  shells in their saved directory either way.
- `[ui] agent_panel_sort = "spaces"` — set through herdr's own settings UI and carried into
  the repo file, because activation moves the config herdr wrote aside to
  `config.toml.backup` and links the repo copy in its place. A live setting not carried
  across is a setting that silently reverts on the next switch.

## Where this sits in the keybind stack

herdr adds a fourth layer under niri → xremap → ghostty (`subsystems/keybinds/` owns the
full picture). Its tmux-style `ctrl+b` prefix is safe here, and the reason is not obvious:

- **Right Ctrl is not a Ctrl.** `input/mac-keys.nix` modmaps it to F13 globally for
  voxtype's push-to-talk, so left Ctrl is the only shortcut Ctrl on this keyboard and a
  prefix chord cannot trip dictation. _Amended 2026-09-15: one left-Ctrl chord now can.
  Dictation's watcher chords moved to Ctrl+Grave (hold) and Ctrl+Shift+Grave (latch), and
  niri swallows both, so they reach no terminal at all. `ctrl+b` is untouched; a herdr or
  ghostty binding on Ctrl+backtick would be the one to avoid._
- **ghostty is exempt from the Super→Ctrl remap**, so its own clipboard binds keep
  working alongside the prefix.
- No collision with ghostty's `ctrl+shift+d` / `ctrl+shift+r` splits.

## Verified

Checked against the built closure on 2026-08-21, before any switch:

- `herdr 0.8.2` runs; the package builds from source through upstream's flake (Apache-2.0,
  Rust + Zig). ghostty is MIT and likewise built from source.
- `nix flake check` passes, including `homeConfigurations`, which is what proves the
  inputs-closure approach works on the standalone Home Manager door where an overlay
  would not.
- Four files resolve correctly in the built home-manager tree: both agent hook scripts,
  grok's `herdr.json`, and `config.toml` resolving through to the working-tree file.
- `herdr integration status` reports `claude: current (v8)` and `grok: current (v1)`.
  Native restore needs v6 and v1 respectively.
- The local `grok` is Grok Build 1.0.0, which uses `~/.grok`, merges `hooks/*.json` and
  takes `--resume` — herdr's integration targets this, not the unrelated third-party
  `grok-cli` that `ai/grok-build.nix` warns about.

## Open

_Amended 2026-09-04: the first three items here were struck. "Switch" and "A server is
already running" died with herdr's removal on 2026-08-23 (header). `dev/shell/ghostty.nix`
is committed and holds `window-decoration = "client"`, not the `"none"` the item described.
The herdr items below stay as the record of the option._

~~**Switch.** Nothing here is live. The build is clean and GC-rooted through `~/nixos/result`.~~

~~**A server is already running** from the store path, started by hand before any switch. It
survives activation, and it reads `config.toml` once at start, so the linked config reaches
it only after `herdr server reload-config` or a server restart. The agent hooks land per
`SessionStart`, so panes already running an agent keep reporting nothing until that agent
is restarted.~~

~~**`dev/shell/ghostty.nix` is uncommitted.** `window-decoration = "none"` is applied in the
working tree and builds, but another session holds a staged edit to that same file which
exists **only in the git index** — a pathspec commit would rewrite the index entry and
drop it with no copy left. Commit it once that work has landed.~~

**Notification routing.** `[ui.toast] delivery = "system"` puts "agent finished" and "agent
needs input" into the OS notification service, which on this box is the Noctalia funnel
(`subsystems/notifications/`). For parallel agent sessions this is the payoff of the
sidebar when you are not looking at it, and it is the next thing to do.

**Plugins.** Plugins are ordinary GitHub repos; discovery is the `herdr-plugin` GitHub
topic plus herdr's in-app marketplace. Two things decide how they land here:

- **They are unsandboxed.** Upstream states plainly that build and runtime commands run as
  your user, inherit your environment, and are neither reviewed nor sandboxed, and that
  `plugin install` executes the repo's build commands at install time. That is the
  unrecognized-input shape `security/airlock/` gives a 30-day quarantine. A star count is
  not a review.
- **`plugin install` is imperative** — it clones into mutable state outside Nix, unpinned
  and lost on a reinstall. `plugin link` takes a local directory, so a flake-pinned
  checkout would keep a plugin declarative like herdr itself. That is the door to use.

Candidates that fit this setup, verified as real plugins and currently maintained:
`AltanS/collie` (drive herdr from the phone over the tailnet, with push), and
`persiyanov/herdr-reviewr` (review and comment on an agent's diff in a pane).

**Worktrees.** `herdr worktree` creates a git worktree per pane, which is the direct
answer to parallel sessions sharing one index — the hazard that keeps this repo on
explicit-pathspec commits. Check it against the rule the `git-worktree-from-branch` skill
enforces before adopting it: if herdr bases new worktrees on the repo default rather than
the current branch, that is exactly the failure the skill exists to catch.

**Smaller.** `herdr completion zsh` for completions. `herdr --remote <host>` to attach over
the tailnet. Renaming `modules/features/dev/shell/` to `dev/terminal/` so code and record
agree.
