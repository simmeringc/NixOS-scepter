---
name: niri-control
description: Drive the niri Wayland desktop through its IPC (niri msg) instead of screenshots or blind keystrokes. Introspect windows, lanes (niri's workspaces), and workspaces; spawn and arrange windows, build grids and splits, jump or create lanes or workspaces, and route to Noctalia/audio/media controls. Use when the user asks to control their desktop, open/tile/arrange/move/split windows, lay tools out in a grid, jump or make a lane or workspace, or "do that thing you did with my desktop" on the niri machine. Trigger phrases: 'open X in a grid', 'tile these', '4-corner split', 'new lane with', 'new workspace with', 'control my desktop', 'arrange my windows'.
user-invocable: true
---

# niri desktop control

You can operate this machine's desktop directly, because niri exposes a structured IPC
(`niri msg`), not just a GUI. Prefer that API over screenshots or blind keystrokes. This box
runs niri + Noctalia + ghostty; the config lives in the nixos repo under
`modules/features/desktop/niri/` (keybinds in `config.kdl`).

Vocabulary (spec 004, subsystems/window-management/): a **workspace** is the top-level
container (the bar pills, Mod+Alt digits, the niri-desktops plugin's unit - its API still
says "desktop": `switchTo`, `moveWindowTo`); a **lane** is what niri itself calls a
workspace (the digit-row pills, Mod+1..9, everything `niri msg` touches:
`focus-workspace`, `move-window-to-workspace`). When the user says "workspace" they mean
the container; workspace-level actions go through
`noctalia-shell ipc call plugin:sc-niri-desktops`, lane-level through `niri msg`.

## Prime directive: pick the most structured interface

1. **Structured IPC first** (`niri msg`, `noctalia-shell ipc`, `wpctl`, `playerctl`, D-Bus).
   Deterministic and introspectable. ~90% of desktop tasks live here.
2. **Input injection** (`dotool`, uinput) only for apps with no API. Brittle: depends on
   focus and timing.
3. **Vision / screenshot computer-use** is the last resort.

If a `niri-*` helper exists on PATH (e.g. `niri-grid`, `niri-monitoring`), prefer calling it
over hand-rolling the sequences below (check `command -v niri-grid`). The primitives here are
the fallback and the source of truth.

## Talk to niri

- The socket is in `$NIRI_SOCKET` for any process niri spawned (already set in your shells).
  If unset: `export NIRI_SOCKET=$(ls /run/user/$(id -u)/niri.*.sock | head -1)`.
- Human-readable: `niri msg workspaces`, `niri msg windows`, `niri msg outputs`.
- Machine-readable (use this): add `-j` for JSON, parse with `jq` (installed). List every
  action with `niri msg action --help`.

## Introspect before you act

Always read current state first; never assume.

```bash
# lanes: idx, focus, and whether empty (active_window_id null == empty)
niri msg -j workspaces | jq -r 'sort_by(.idx)[] | "idx=\(.idx) id=\(.id) focused=\(.is_focused) empty=\(.active_window_id==null)"'
# windows with grid position [column,row] (both 1-based) and title
niri msg -j windows | jq -r '.[] | "ws=\(.workspace_id) [\(.layout.pos_in_scrolling_layout|join(","))] \(.title)"'
```

`.layout.pos_in_scrolling_layout` is `[column, row]`. This is how you verify a layout worked.

## Core actions (`niri msg action ...`)

- **Spawn:** `spawn -- <cmd> [args]` (execs directly, no shell; opens on the focused lane).
- **Focus:** `focus-workspace <idx>`, `focus-column-left|right|first|last`, `focus-window-up|down`.
- **Move:** `move-column-left|right`, `move-window-up|down`, `move-column-to-workspace <idx>`.
- **Columns:** `consume-window-into-column` (pull the window to the right into this column,
  stacking it below), `expel-window-from-column` (the inverse).
- **Size:** `set-column-width "50%"` / `"+10%"` / `"-10%"`; `set-window-height ...`.
  A percent with no sign is absolute; with `+`/`-` it is relative.
- **Overview:** `toggle-overview` (zoomed-out view of the active workspace's lanes).

niri's layout is a scrolling row of **columns** (horizontal), each holding one or more
**windows** stacked vertically. A "row of N" is N columns; a "grid/split" is columns with
stacked windows.

## Recipe: open a command in its own terminal window

ghostty runs single-instance here, so a plain `ghostty -e CMD` can be swallowed by the running
instance (it opens a shell window and ignores the command). Force a fresh instance:

```bash
niri msg action spawn -- ghostty --gtk-single-instance=false -e btop
# wrap one-shot or non-terminal commands in a shell:
niri msg action spawn -- ghostty --gtk-single-instance=false -e sh -c 'watch -n 2 sensors'
```

## Recipe: spawn onto a specific lane (race-free)

`spawn` places a window on whichever lane is focused when the window *appears*, not
when the action was sent. If focus changes in between (the user is clicking around, or a
prior step moved it), the window lands on the wrong lane. So when the user names a
target ("open it on lane 2", "over here"), do not focus-then-spawn and hope: move the
window by id once it exists.

```bash
# step 1 (one tool call): snapshot ids, then spawn
niri msg -j windows | jq '[.[].id]'        # remember this list
niri msg action spawn -- ghostty --gtk-single-instance=false -e btop
# step 2 (a LATER tool call, so the window exists; no sleeps): identify the new window.
# Match by app_id when unambiguous; diff against the step-1 id list when several windows
# share an app_id (e.g. many ghostty windows).
niri msg -j windows | jq -r '.[] | "id=\(.id) ws=\(.workspace_id) app=\(.app_id)"'
# step 3: move it to the requested lane; --focus false leaves the user's view alone
niri msg action move-window-to-workspace --window-id <id> --focus false <idx-or-name>
```

Verify the window's `workspace_id` afterward. Treat the lane the user named (or the
one focused when they asked) as the target; a bare "open X" with no target means the
focused lane, where a plain spawn is fine.

For an app that should *always* open on a fixed lane, that is persistent config, not
IPC: a named lane plus a `window-rule` with `open-on-workspace` in
`desktop/niri/config.kdl` (a repo change, see Safety).

## Recipe: place a window on another WORKSPACE, quietly

The recipe above is lane-level. Workspace-level placement goes through `wslayout`, and
the reason to prefer it is that it does not move the user, who works in parallel across
several sessions and is interrupted by a view that jumps.

```bash
wslayout window send <window-id> <workspace>   # quiet: moves the window, not the view
wslayout window newlane <window-id>            # fresh lane on the FOCUSED display
```

Both use `move-window-to-workspace --focus false` underneath and neither switches
workspace. One caveat on `newlane`: it pins the target display first, so if the keyboard
is on another monitor it moves there. Same display, no movement at all.

**A workspace with no lanes yet takes the window on its parked anchor** (`desk:N`, which
lives on the off-screen parking output). That is by design — the anchor seed converts to
a real lane when the workspace is switched into — but the window is invisible and
mis-sized until then, and `wslayout show` will not list it. To have something visible
immediately, seed the workspace at creation instead:

```bash
wslayout desktop new --for-window <window-id>   # creates in the background, already seeded
```

**Never switch the user's view unasked.** `noctalia-shell ipc call plugin:sc-niri-desktops
switchTo <n>` and `niri msg action focus-workspace` both yank them out of what they are
doing. Place the window, then say where it is and let them go there. Switch only when
they ask to be shown something.

## Recipe: N tools tiled on a fresh lane

```bash
# 1. find an empty lane (niri keeps a trailing empty spare) and focus it
empty=$(niri msg -j workspaces | jq -r 'map(select(.active_window_id==null)) | sort_by(.idx) | .[0].idx')
niri msg action focus-workspace "$empty"
# 2. spawn each tool; they land as columns on this now-focused lane
for c in 'btop' 'nvtop' 'watch -n 2 sensors'; do
  niri msg action spawn -- ghostty --gtk-single-instance=false -e sh -c "$c"
done
```

## Recipe: 2x2 grid (four windows into four corners)

Start from four single-window columns, merge into two columns of two, size to half-width:

```bash
niri msg action focus-column-first
niri msg action consume-window-into-column      # col1 eats col2 -> [A/B][C][D]
niri msg action focus-column-right
niri msg action consume-window-into-column      # -> [A/B][C/D]
niri msg action focus-column-first; niri msg action set-column-width "50%"
niri msg action focus-column-right; niri msg action set-column-width "50%"
niri msg action focus-column-first               # land on the top-left
```

Verify: positions should read `[1,1] [1,2] [2,1] [2,2]` and tile sizes should be equal.
Generalize to an N-column grid by consuming `(rows - 1)` times per column.

## Gotchas (learned the hard way)

- **ghostty single-instance:** always `--gtk-single-instance=false -e CMD`, or the tool may
  not run in the new window.
- **Order of operations, not sleeps:** some harnesses block foreground `sleep`. Spawn windows
  first, then in a *later* step (once they exist) do the focus/consume/size work. Do not race
  window creation.
- **Focusing a lane moves the user's view**, and so does switching workspace. Do neither
  unless they asked to be shown something: they run parallel sessions and a view that jumps
  interrupts whichever one they are typing in. Both placement recipes above leave the view
  alone -- use them and report where the window went.
- **List order is not spatial:** the array from `niri msg -j windows` is not left-to-right.
  Navigate spatially with `focus-column-first`/`focus-column-right`, don't trust index order.
- **Privileged tools:** `bandwhich` needs root (CAP_NET_RAW). Spawn
  `sh -c 'sudo bandwhich; exec zsh'` so the window survives a cancelled prompt. General `sudo`
  prompts for a password (only `nixos-rebuild` is passwordless on this box).

## Other desktop IPC on this box

- **Noctalia shell** (launcher, lock, clipboard, window switcher):
  `noctalia-shell ipc call launcher toggle|clipboard|windows`, `... lockScreen toggle`.
  Enumerate the surface with `noctalia-shell ipc show`.
- **Audio (PipeWire):** `wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%+`,
  `wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle`, `wpctl status`.
- **Screenshots:** `niri msg action screenshot` / `screenshot-window`.
- **Media / brightness:** `playerctl ...`, `brightnessctl ...` when present (`command -v` first).
- **Input injection fallback** (no-API apps): `dotool` (installed via the niri session module,
  `desktop/niri/niri-session.nix`) types and presses keys through uinput on Wayland.
  `xdotool`/`wtype` do NOT work here.

## Safety

Lean read-heavy and additive: introspect, spawn, and arrange freely. Ask first before anything
destructive or session-ending: `quit` (ends the session), closing windows you did not open,
`sudo`, killing processes. Do not change persistent config from this skill: keybinds and
defaults belong in the nixos repo (`desktop/niri/config.kdl`), committed, not set at runtime.
