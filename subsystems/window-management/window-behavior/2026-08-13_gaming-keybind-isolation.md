# 2026-08-13_gaming-keybind-isolation.md: scoping keybinds and audio to a focused game

_Snapshot: 2026-08-13. Status: SHIPPED AND VERIFIED, gamescope ABANDONED. The feature ended
up generic and is named for what it does: **fullscreen-focus**, living at
`modules/features/desktop/niri/fullscreen-focus/` under `my.desktop.niri.fullscreenFocus`.
The trigger is any FULLSCREEN window, not a Steam-game match: while one is focused, niri is
swapped onto a cut-down bind set, an unfocused fullscreen app's audio mutes, and the one
evdev grabber no compositor can suppress, `voxtype-ptt-watcher.service`, is paused (the
unit swap list is empty by design; PTT on Right Ctrl, F13, keeps working sealed in).
gamescope was removed entirely (see
"gamescope + Steam: BLOCKED" below for why, kept because the diagnosis is not obvious).
Subject: `desktop/niri/fullscreen-focus/`, `ai/voxtype/`, `desktop/niri/config.kdl`._

## The mechanism, in one paragraph

niri accepts a config path at runtime (`niri msg action load-config-file --path`). The
daemon watches niri's event stream, and when the focused window is fullscreen it generates a
config from the LIVE one with the `binds` block swapped for a minimal set, validates it, and
loads it. Leaving fullscreen loads the real config back. No keyboard grab, no inhibitor, no
cooperation from the application.

**"In front" is not "holds the keyboard", and reading niri literally gets this wrong.** When
a layer surface takes input — the capture picker, the launcher, the notification centre —
niri emits `WindowFocusChanged{id:null}` and nothing else. Taken at face value that says the
fullscreen window was left, so the binds were restored and the game unmuted while it was
still filling the screen. The signal that survives is the focused lane's
`active_window_id`: verified on the live event stream, opening slurp over a fullscreen window
emits the null focus and **no** `WorkspaceActiveWindowChanged`, while focusing a real window
emits both. So `effective_focus` falls back to the lane's active window whenever nothing
holds the keyboard, and needs no timer to do it — switching to an empty lane makes that
active window `None` on its own, which is exactly the stranded-and-muted-forever case a
timer would otherwise be guarding.

This is why a screenshot taken inside a game does not break the seal: every `Hyper+1..6`
opens slurp first, so before this the ladder unsealed the session it was invoked from. A real
window taking focus (satty, the annotation editor) still counts as leaving, deliberately —
the daemon cannot tell it from a browser you tabbed to, and muting a fullscreen video you
tabbed away from is the daemon's main job.

**A fullscreen bind set MUST contain a way out of fullscreen.** This was learned the hard
way: `Mod+Shift+F` fullscreened a Firefox window, niri considered it fullscreen while
YouTube's own player did not, the binds stripped, and the only listed exit was an overview
key that did not un-fullscreen. That is a locked session. There are now deliberately three
exits, `Mod+Shift+F`, `Mod+D` and `Hyper+D`, and `ExecStopPost` restores the real config so
even a SIGKILL of the daemon cannot strand the workspace.

**Every bind in that set carries `allow-inhibiting=false`.** That is the precedence
guarantee: niri handles them itself and never passes them to the window, even for an app
that has asked niri to stop processing shortcuts (a VM, an RDP client). Without it, a
well-behaved app taking the grab would swallow the exits.

**The exits do not second-guess themselves.** An earlier version had `Mod+Shift+F` check
whether un-fullscreening took and fall back to the overview. That fallback raced niri's own
animation and sometimes landed in the overview when the toggle had worked, so pressing
fullscreen sometimes did something other than fullscreen. Fullscreen must fullscreen; the
overview is its own key.

## Two findings that make audio work at all

**1. niri reports xwayland-satellite's pid for EVERY X11 window.** Confirmed live: Godot's
window and Steam's window both reported pid 1273478, which is `xwayland-satellite` itself.
So attributing audio streams to windows by process ancestry silently fails for every X11
app, which is every Proton game. Game audio would never have been scoped, and the failure is
invisible: no error, just no muting.

**2. PipeWire's stream properties carry the missing signal.** `media.name` is the page title
for a browser stream ("<page> - YouTube", which appears inside the window title), and
`application.name` is the app's own name ("Tyr", "Godot Engine Editor"). So attribution is
layered: stream name inside a window title first (the only thing that separates two windows
of one browser, which share a process), then process ancestry, then app name (which is what
rescues the X11 case). Anything still ambiguous is left audible, because muting something
the user is looking at is a far worse failure than a stray sound.

## The problem is three stacked layers, not one

Keys pass through three independent grabbers before a game sees them. Fixing one layer does
nothing for the other two, which is why the obvious single fixes all fall short.

| layer | component | what it steals in-game | can gamescope stop it? |
| --- | --- | --- | --- |
| evdev (hardware) | `voxtype.service` (hold Left Ctrl PTT), `voxtype-middle-ptt.service`. _Amended 2026-09-04: the live units are `voxtype.service` (Right Ctrl, F13), `voxtype-ptt-watcher.service` and `voxtype-duck.service`; there is no middle-ptt unit_ | Ctrl = crouch starts dictation; `voxtype-duck.service` ducks game audio to listen; transcript is typed into the game | **No** |
| evdev (hardware) | `xremap` (`input/mac-keys.nix`) | Caps->Hyper kills Caps as a game key; `Alt+Left/Right` -> `Ctrl+arrow`; `Super+C/V/X/A/Z` | **No** |
| compositor | niri binds | `Mod+Q` closes the game, `Mod+arrows` tile it, launcher/overview/etc. | **Yes** |

voxtype is the worst of the three and the least obvious. Left Ctrl is crouch in effectively
every shooter, and `mac-keys.nix` already documents why voxtype cannot filter it out by
device: xremap grabs the physical keyboards exclusively, so voxtype only ever hears xremap's
virtual output. Both sit below the Wayland session entirely, so no compositor-level or
client-level mechanism reaches them.

## The seal is keys and audio, not the screen

The daemon has three jobs — the bind set, per-app audio, the dictation unit — and
notifications are in none of them. Nothing under `fullscreen-focus/` touches the
notification daemon, no do-not-disturb is keyed off the sealed state, and `config.kdl`
carries no `layer-rule`. A card drawn over a sealed window is drawn by Noctalia, on the layer
Noctalia asked for, and the seal never sees it.

That layer is overlay. `notifications.overlayLayer` is `true` (upstream's default, and what
is live in `settings.json`), and `Notification.qml`, `ToastScreen.qml` and `OSD.qml` all map
it to `WlrLayer.Overlay` rather than `WlrLayer.Top`. niri's wiki states the consequence
directly: a focused fullscreen window "will render above the top layer", and "only the
overlay layer will show up on top of full-screen windows". So notifications, toasts and the
OSD appear over a fullscreen game exactly as they do on the desktop, and a sticky card (the
notifications subsystem) stays there until dismissed by hand. Suppressing them in fullscreen
would be a new dial, not a setting already present.

Sound does not come with them: `notifications.sounds.enabled` is false. Were it turned on,
the audio rule above would not mute it either — the stream belongs to noctalia-shell and is
attributed to no window, and an unattributed stream is deliberately left audible.

Read from config, not tested live: the check is one `notify-send` while a fullscreen window
holds focus.

## Verified

1. **niri implements the inhibitor.** `zwp_keyboard_shortcuts_inhibit_manager_v1` and
   `zwp_keyboard_shortcuts_inhibitor_v1` are both present in the niri 26.04 binary.
2. **`allow-inhibiting=false` is valid config.** Accepted by `niri validate`.
3. **`niri msg action toggle-keyboard-shortcuts-inhibit` exists**, described as "Enable or
   disable the keyboard shortcuts inhibitor (**if any**) for the focused surface". The niri
   docs confirm the mechanism is client-initiated: "Applications ... may request that niri
   stops processing its keyboard shortcuts", and the action is "an escape hatch ... so a
   buggy application can't hold your session hostage". It overrides an existing request. It
   cannot invent one.
4. **No window rule can force an inhibitor.** Probed `block-keyboard-shortcuts`,
   `inhibit-keyboard-shortcuts`, `keyboard-shortcuts-inhibit`, `allow-inhibiting`,
   `force-inhibit-shortcuts` as window-rule keys. All five rejected by `niri validate`.
5. **xwayland-satellite 0.8.2 has no inhibitor support at all.** `grep -aoiE '[a-z_]*inhibit[a-z_0-9]*'`
   over the binary returns zero matches.

   **(3) + (4) + (5) is the load-bearing result: a Proton/X11 game running through
   xwayland-satellite can never take the grab, by any configuration. gamescope is not a
   preference here, it is the only available mechanism.** gamescope is a native Wayland
   client and can request the inhibitor on the game's behalf.
6. **niri binds fire on press only.** `on-release=true` and `release=true` are both rejected
   by `niri validate` (`repeat`, `cooldown-ms`, `allow-when-locked` are accepted). So voxtype's
   hold-to-talk cannot be reimplemented as a niri bind without becoming press-to-start /
   press-to-stop. Rejected, see Decisions.
7. **The event stream carries what the helper needs.** `OverviewOpenedOrClosed`,
   `WindowFocusChanged`, `WindowOpenedOrChanged` and `WindowClosed` are all present.
8. **Window pids are available.** `niri msg --json windows` reports `pid` per window.
9. **Audio is addressable per process.** `pw-dump` exposes `application.process.id` on
   `Stream/Output/Audio` nodes (confirmed live for Firefox and Godot). `wpctl set-mute` is
   available. **`pactl` is not installed**, so use `wpctl`.
10. **xremap can exempt games.** `application.{only,not}` works on modmap as well as keymap,
    and accepts regex as `/pattern/`.
11. **gamescope runs correctly on this machine.** 3.16.25, verified bare and under
    `steam-run`: backend created, own Xwayland started, PipeWire stream attached, child
    reaped, exit 0. The cross-GPU pin does not affect it.
12. **Steam's `LD_LIBRARY_PATH` breaks every nixpkgs binary, and this is the whole reason
    gamescope appeared to fail.** Steam exports a path leading with its bundled Ubuntu
    runtime, and everything it launches inherits it. Under that path even plain coreutils
    dies: `timeout: libattr.so.1: version 'ATTR_1.3' not found`. gamescope inherits it too,
    cannot resolve its own libraries, and aborts with `Failed to create backend`, which reads
    exactly like a GPU fault and is not one.

    Two consequences that cost real time to find:
    - The clearing has to use the shell builtin `unset`, not `env -u`. `env` is coreutils and
      cannot itself load under the poisoned path, so it fails before it can fix anything.
    - `programs.gamescope.capSysNice` must stay off. It setcaps the binary, pressure-vessel
      cannot pass the capability down, and gamescope aborts with `failed to inherit
      capabilities: Operation not permitted`, leaving nothing in the journal.

    Both are handled by the `gamescope-run` wrapper in `gaming/gamescope.nix`, which clears
    the loader variables for gamescope and re-exports them for the game alone.
13. **Steam's FHS sandbox has a private, empty `/tmp`.** Anything placed there by the host is
    invisible to a game's launch options. Debug helpers go under `$HOME`.

## Design

The insight that keeps this small: drive everything off niri's own state (overview open,
window focused) rather than off a "game mode" the user has to toggle and remember. Workspace
state and game state then cannot disagree, and N games work exactly like one.

**Two new binds, both `allow-inhibiting=false`. Nothing existing changes behavior.**

```kdl
Mod+Ctrl+Alt+Shift+Escape allow-inhibiting=false hotkey-overlay-title="Leave Game [Hyper+Escape]" { toggle-overview; }
Mod+Ctrl+Alt+Shift+G      allow-inhibiting=false hotkey-overlay-title="Force-release Keyboard Grab [Hyper+G]" { toggle-keyboard-shortcuts-inhibit; }
```

Hyper is Caps (`input/mac-keys.nix` modmap), a four-modifier chord no game can bind. `Mod+D`
was tried as the door and rejected: it is already native everywhere, but it is a two-key chord
a game could plausibly claim, and the entire value of this design is that the door cannot be
taken away from inside the room. Collision-proof beats familiar for the one key that has to
work.

`toggle-overview` rather than `open-overview` makes the return trip symmetric for free: Hyper+
Escape out of the game, Hyper+Escape again to drop straight back in. Enter still works as
niri's own default for landing on a *different* window, so both existing habits survive.

Hyper+G is the panic key, and it is what niri's own docs recommend binding ("so a buggy
application can't hold your session hostage"). It exists because the inhibitor control is a
blind toggle with no read-back (Open 2), so a manual resync must always be reachable.

`Mod+D` and `Mod+MouseMiddle` stay inhibitable. gamescope runs with `--force-grab-cursor`, so
the pointer binding is unreachable from inside a game regardless.

**A `game-focus` helper daemon** does the arming, muting and dictation gating, reacting to
`OverviewOpenedOrClosed` and `WindowFocusChanged`:

| trigger | action |
| --- | --- |
| overview opens | drop the focused game's grab; mute all games; start voxtype + voxtype-middle-ptt |
| overview closes onto a game | re-arm that game's grab; unmute that game only; stop voxtype + voxtype-middle-ptt |
| overview closes onto a non-game | nothing re-arms; games stay muted; dictation stays on |
| focus moves to a game (click, `Mod+arrow`, lane switch) | as "closes onto a game" |
| focus leaves a game | mute that game; start voxtype + voxtype-middle-ptt |

Muting matches PipeWire nodes by walking the `/proc` ppid chain up to the window's pid, not by
pid equality: under gamescope the window pid is gamescope and the game is a descendant, and
Proton games sit under a wine process tree.

Multiple concurrent games fall out for free. Each gamescope instance is its own window with
its own process tree, so the focused game holds the grab and makes sound while the rest sit
muted. The helper needs no notion of "how many games" at any point; it only ever asks whether
the currently focused window is one.

**There is no direct game-to-game switch, and that is correct.** Every app-switching chord on
this workspace (`Mod+Grave`, the workspace chords, `Mod+arrow`) is itself a niri bind, so a game
holding the grab suppresses all of them. Hyper+Escape is the only key that pierces it.
Switching from game A to game B is therefore always Hyper+Escape out to the overview,
navigate, Enter in. That is the same shape as the Windows behavior being copied, and it is
the intended cost of the game being genuinely sealed: exactly one door, no exceptions to
reason about.

**gamescope launch options**, per game in Steam:

```
gamescope-run -f -W 3840 -H 2160 -w 2560 -h 1440 --force-grab-cursor --backend sdl -- %command%
```

`--backend sdl` is not optional. The niri wiki states the default Wayland backend does not
lock the cursor properly, and separately gamescope's own `Super+*` hotkeys fail to bind when
nested in Wayland (ValveSoftware/gamescope#1902), with `--backend sdl` given as the
workaround. We do not depend on gamescope's `Super+G` grab toggle in any case; the escape
hatch is the niri bind above, which is strictly more reliable.

## Decisions

- **Caps stays remapped to Hyper globally, including in games.** User's call. The cost is that
  Caps is not available as a game key. It has since become the payoff too: the
  `Hyper+1..6` capture ladder is carried in the fullscreen bind set with
  `allow-inhibiting=false` (`desktop/niri/fullscreen-focus/`), so screenshots, OCR and
  recording all fire inside a game and a keyboard grab cannot take them back. Superseded:
  this decision originally recorded the ladder as suppressed while a game holds the grab.
- **voxtype stays at the evdev layer.** Moving it to a niri bind was considered and rejected on
  Verified (6): it would trade hold-to-talk for a press/press toggle, and would break
  `voxtype-middle-ptt` the same way. Stopping the two services while a game is focused costs
  nothing and preserves the feel everywhere else.
- **Hyper+Escape is the single door.** Chosen over `Mod+D` because a game cannot bind four
  modifiers, and a door a game can claim is not a door. Hyper+G is the only other bind marked
  `allow-inhibiting=false`, and it is a recovery control rather than a navigation one.
  Superseded twice: the door is now Hyper+D, not Hyper+Escape, and as of 2026-08-23 `Mod+D`
  is bound alongside it (user's call, so the desktop chord keeps working sealed in). Hyper+D
  remains as the door that cannot be claimed from inside; the trade-off is recorded at the
  bind itself in `fullscreen-focus.nix`.
- **The xremap game exemption is now optional and narrow.** With gamescope taking the
  compositor layer, the only remaining xremap rule likely to bite is `mac-nav-keys`
  (`Alt+Left/Right`). Exempt that rule with `application.not: ["/^steam_app_/", "gamescope"]`
  if it actually shows up in play. The Caps->Hyper modmap stays global per the decision above.

## gamescope + Steam: BLOCKED, and where exactly

gamescope works on this machine. What does not work is gamescope wrapping a game that Steam
launches. The blocker is precisely located, and it is not the GPU, not niri, and not gamescope.

**Everything below was proven working, in this order, each ruling out a suspect:**

| test | result |
| --- | --- |
| `gamescope -- true` | backend up, child reaped, exit 0 |
| `gamescope -- xeyes` (X11, draws) | window mapped in niri, title propagated |
| `gamescope -- vkcube` (Vulkan, draws) | window mapped instantly |
| `steam-run gamescope -- vkcube` (inside Steam's FHS sandbox) | window mapped instantly |
| `gamescope --prefer-vk-device 10de:2c02` | selects the RTX 5080, composites, no errors |

So gamescope composites Vulkan clients on the dGPU and presents them to an AMD-rendered niri
without trouble, even inside Steam's FHS sandbox. The cross-GPU pin is not the problem.

**The blocker is pressure-vessel overriding the display.** gamescope hands its child
`DISPLAY=:2` (its own Xwayland) and clears `WAYLAND_DISPLAY`. Confirmed directly:

```sh
gamescope ... -- sh -c 'echo $DISPLAY'   # -> :2
```

But the game inside the container receives:

```
DISPLAY=:0                 # xwayland-satellite, the HOST
WAYLAND_DISPLAY=wayland-1  # niri, the HOST
```

The Steam Linux Runtime resets both to the host's. The game therefore renders straight to
niri and never connects to gamescope at all. The signature is unmistakable once known:
**gamescope sits at 0% CPU with no window while the game burns a full core.** It presents as
a GPU fault or a failed launch, and is neither.

Tried and did NOT fix it:
- `--expose-wayland` (on the theory that pressure-vessel wants gamescope's Wayland socket,
  given Steam sets `GAMESCOPE_WAYLAND_DISPLAY=/run/pressure-vessel/gamescope-socket`).
- `pkgs.gamescope` unwrapped instead of `config.programs.gamescope.package`, on a NixOS
  report that the `programs.gamescope` wrapper breaks Steam launches.

Both were reverted rather than left in on a hunch. Next avenues, untried: disabling the
container for one game (`PRESSURE_VESSEL_*`), or `programs.steam.gamescopeSession` which puts
Steam itself inside gamescope so no boundary exists to cross.

Note Tyr Playtest is a bad test case: its executable never starts even WITHOUT gamescope,
with Wine fully up. EthrA (`steam_app_4986460`) is the known-good game.

## Open, ranked

### 1. ~~gamescope on this machine's cross-GPU arrangement~~ RESOLVED, it works

The worry was that gamescope picks its own DRM device and would not survive niri's renderer
being pinned to the AMD iGPU (`debug.render-drm-device`, `pci-0000:10:00.0`) while DP-3 scans
out on the NVIDIA card. It survives it. `gamescope -w 640 -h 480 --backend sdl -- true` comes
up clean both bare and under `steam-run`: backend created, own Xwayland started, PipeWire
stream attached, child reaped, exit 0. The cross-GPU pin is a non-issue for gamescope.

Everything that looked like this failing was Verified (12) instead.

### 2. Inhibitor state tracking

`toggle-keyboard-shortcuts-inhibit` is a toggle, not a set, and niri exposes no read of the
current state through `niri msg`. The helper must therefore track which windows it believes
are grabbed rather than flipping blindly, or it inverts the first time gamescope re-requests
the grab on its own. Whether gamescope re-requests on every focus gain is unknown and needs
observing against a running game.

### 3. What `Mod+Q` does to a gamescope window

Whether niri's `close-window` reaches the game as a graceful quit request or terminates
gamescope and takes the game with it. Assume the ungraceful case until measured, and use the
game's own quit menu when a save is at stake.

### 4. The actual app-id

Assumed `steam_app_<id>` from WM_CLASS through xwayland-satellite, unverified because it
needs a running game. Both the helper's game-detection and any xremap exemption match on it.
Resolve with, while a game is open:

```sh
niri msg --json windows | jq '.[] | {app_id, title, pid}'
```

_Closed 2026-08-21: verified on WARDOGS, the app-id is `steam_app_<appid>` through
xwayland-satellite, and `config.kdl` carries the `^steam_app_` rule (open on DP-3,
open-fullscreen)._

## Implementation sketch

| file | change |
| --- | --- |
| `modules/features/gaming/gamescope.nix` (new) | `programs.gamescope.enable`, `capSysNice`; host toggle `my.gaming.gamescope.enable` alongside `my.gaming.steam.enable` |
| `modules/features/gaming/game-focus.nix` (new) | the helper, as a systemd **user** service, `partOf`/`after` `graphical-session.target`, matching `niri-session.nix`'s pattern so it logs to the journal and restarts on failure |
| `modules/features/desktop/niri/config.kdl` | the two Hyper binds above, in a `#"Gaming"` cheatsheet section; a `window-rule` matching the game app-id with `open-fullscreen true` |
| `modules/features/input/mac-keys.nix` | optional, deferred: `application.not` on `mac-nav-keys` only |

New modules are invisible to `nixos-rebuild` and `nix flake check` until `git add`-ed.

The helper needs no privileges: it reads `NIRI_SOCKET`, shells out to `wpctl` and
`systemctl --user`, all of which the session user already has. It must restore voxtype on its
own exit (`ExecStopPost`), or a crash mid-game leaves dictation dead.

## Next action

Run one game through gamescope and answer Open 1-4 in a single pass, then write the findings
back into this file and flip the status line. Nothing above is trustworthy until that
happens: the whole design turns on behaviors (device selection, inhibitor re-request timing,
the real app-id) that only appear with a game on screen.

First launch, in Steam under Properties > Launch Options:

```
gamescope-run -f -W 3840 -H 2160 -w 2560 -h 1440 --force-grab-cursor --backend sdl -- %command%
```

Then, with the game running, check the app-id assumption before anything else, since a wrong
pattern silently disables the daemon:

```sh
niri msg --json windows | jq '.[] | {app_id, title, pid}'
journalctl --user -u game-focus -f
```

## Amendment (2026-08-25): the seal has to know niri binds in two places

`strip_binds_block` removed the wrong block, and the bug arrived from outside this
subsystem entirely. niri 26.04 ships a most-recently-used window switcher in a top-level
`recent-windows` node that carries a **second `binds` block** of its own; the day
`config.kdl` started declaring that node, the stripper's `\s*binds\s*\{` anchor matched the
nested, indented one.

The failure is quiet and the wrong way round. It did not open the seal - the top-level
block was still removed, because the loop resets and strips *every* match - but it left
`recent-windows { }` behind, and an empty node is not "no switcher": it is **the node's
defaults**, which put the switcher back on its stock Alt+Tab. So sealing into a game
silently added a compositor window switcher on the one chord a game is most likely to
have its own meaning for.

Fix: anchor the match at column zero (`binds\s*\{`, no leading `\s*`). Only the real
top-level block is unindented, and a niri release adding a third node with its own binds
cannot break it either. The docstring already said "top-level"; the regex did not.

### The seal has to DISABLE the switcher, not just leave it alone

The first fix left `recent-windows`' `Mod+Tab` alive inside the seal on the theory that a
switcher which never touches the window is a harmless extra way out, like the overview.
That lasted one afternoon of hands-on: **the seal stopped holding**, and the user saw the
full desktop bind set - both switchers included - while a fullscreen window still filled
the screen.

The mechanism is this daemon's own central signal turned against it. Opening the switcher
takes the keyboard, so niri reports **no focused window**, which is exactly what
`effective_focus` treats as having left the fullscreen window. Past `FOCUS_GRACE_SECONDS`
the seal lifts, the normal config loads, and now everything works - including the quick
switcher on Alt+Tab, which is what made it obvious from the outside.

Measured, with a throwaway fullscreen window:

- sealed and idle for six seconds: no state change at all, the seal is stable on its own;
- one held `Mod+Tab`: `binds: normal set` logged *during* the hold.

So the generated config now carries `recent-windows { off }`, written by the daemon,
replacing whatever the live config declares. **Off, not absent** - an absent node means
niri's defaults, which is the switcher back on Alt+Tab, so deleting the node arms it
rather than disarming it. The exits stay what they always were: `Mod+Shift+F`, `Mod+D`,
`Hyper+D`.

The rule this leaves: **nothing that takes the keyboard can be a way out of the seal.** Not
because it touches the window, but because "a surface holds the keyboard" and "the user
left the fullscreen window" are the same observation from where this daemon stands.

The general lesson for this daemon: **it edits a config whose schema is not ours.** Every
assumption it makes about `config.kdl`'s shape is a standing bet on niri's grammar not
growing, and this one lost within a day of the grammar growing. The other such assumption
still in place is that the exits it substitutes are spelled the way the current niri
expects.
