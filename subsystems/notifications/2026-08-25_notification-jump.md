# 2026-08-25_notification-jump.md: the chord that takes you to the sender

_Snapshot: 2026-08-25. Status: **BUILT, SWITCHED, AND VERIFIED END TO END** — the
resolution ladder against real traffic, the cross-workspace focus onto a parked workspace,
and the chord itself fired through the real input pipeline. Subject:
`desktop/niri/notification-jump/` (`notification-jump.nix`,
`notification-source-recorder.py`, `notify-jump.py`), `desktop/niri/config.kdl` `binds{}`._

`Mod+Alt+Tab` goes to the window that sent the most recent notification, wherever it
lives — another lane, another workspace, another display. `Mod+Alt+Shift+Tab` walks back
toward the newest. This is the acting half of the funnel: `2026-08-18_notification-routing.md`
put every event in one place to be *seen*, and this is how one gets *answered*.

## The problem is which window, not which app

A notification names an app. It does not name a window, and on this desktop the difference
is the whole feature. The last hundred notifications in Noctalia's history break down as:

| Sender | Count |
|---|---|
| Ghostty | 37 |
| Trading View | 21 |
| Notify-send (this repo's capture scripts) | 12 |
| Tray-icon | 11 |
| Workspaces / Lanes / Windows (this repo's chords) | 13 |
| Ram-alert, Satty | 6 |

The plurality is Ghostty saying "Claude is waiting for your input", and there are seven
Ghostty windows. An app-id match sends you to the one you used last, which is the one you
were already looking at — the chord would look like it fires and does nothing. **Anything
that cannot tell two windows of one app apart does not solve this.**

## The sender's pid can, and it is only knowable on the bus

Every Notify call arrives on a D-Bus connection, that connection belongs to a process, and
each Ghostty window here IS its own process. So the sender pid names the window exactly.
Measured on the wire 2026-08-25:

- A probe Ghostty's OSC 777 notification came from `:1.154424`, which the bus resolved to
  pid 3976754 — the exact pid `niri msg --json windows` reported on that window.
- Two real "Claude Code" notifications minutes apart resolved to 3948918 and 3952499:
  **two different Ghostty windows, correctly told apart**, which is the case that motivated
  all of this.
- Trading View sends a `sender-pid` hint of its own (3906632), again matching its window.

**Nothing in the notification carries this for the case that needs it.** Ghostty's hints are
`desktop-entry=com.mitchellh.ghostty`, `urgency`, `image-path`, and one `default` action —
no `sender-pid` at all. libnotify DOES send `sender-pid`, so `notify-send` needs no bus
lookup, but libnotify is not the sender that matters here. Both measured the same day.

Two consequences follow, and both are forced rather than chosen:

- **This cannot be a noctalia-shell patch.** Quickshell's `Notification` type exposes
  `hints` (verified in its `.qmltypes`) and never the sender. Inside the shell the
  information does not exist. Every other receiver-side dial in this subsystem is a patch;
  this one cannot be.
- **It cannot run at press time.** A script that notifies and exits has a terminal window
  for an ancestor, which is where you want to land — but by the time a key is pressed
  `notify-send` is gone, `/proc` with it, and the ancestry is unrecoverable. The pid CHAIN
  is walked at notification time because that is the only moment it exists.

## The two parts

`notification-source-recorder` is a user service holding a `busctl --user monitor
--json=short` on the session bus. Per Notify call it records app name, desktop entry,
summary, and the sender's pid chain into `$XDG_RUNTIME_DIR`, newest first, capped at 32.
No body — bodies are the sensitive half and nothing needs them. Runtime rather than cache
is right on the merits too: pids and window ids mean nothing across a session boundary, so
the record SHOULD die at logout.

The transport is structure over quiet, deliberately. busctl's service argument narrows
almost nothing (measured: ~2.6 KB/s, ~9 messages/s of unrelated bus traffic, all dropped by
a member check at a cost too small to measure). `dbus-monitor` takes a real match rule and
would be silent, but prints a text format whose arrays and variants must be hand-parsed —
and a notification body is arbitrary text that can look like D-Bus syntax. A feed that
reads one field by name cannot mis-parse it.

`notify-jump` is the CLI the binds spawn. It reads that file, reads `niri msg -j windows`,
resolves, and focuses.

## The ladder, and why an unresolvable record is silence rather than an error

1. An `appIdMap` override from the repo. Explicit beats every heuristic, because its reason
   to exist is that one of them was wrong. An override naming an app-id nothing is running
   is a MISS, not a fall-through to the guesses it was written to stop.
2. **The sender's pid chain.** The only tier that separates two windows of one app.
3. The `desktop-entry` hint against the window's app-id.
4. The notification's app name against the app-id.
5. A substring of either, four characters or more.

Tiers 3–5 normalise both sides to letters and digits, lowercased, and also compare the last
dot-separated segment of each. That is what makes "Trading View" find app-id `TradingView`
and "Ghostty" find `com.mitchellh.ghostty` with nothing configured. The four-character floor
stops short names colliding their way into the wrong app. Where a tier matches several
windows the most recently focused one wins (`focus_timestamp`), the same rule as focus-app.

**A record that resolves to nothing is skipped and the walk moves down.** This is what keeps
this repo's own notifications out of the way *without a list to maintain*: a capture script's
`notify-send` has niri for a parent and ram-alert has systemd, neither ancestor owns a window,
so those records can never resolve. `ignoreApps` exists for a sender that DOES own a window
and that you never want to be taken to; it is empty by default and expected to stay that way.

## The focus goes through the plugin

`focus-window --id` cannot cross a WORKSPACE: the lanes of a workspace that is not on screen
are parked on the invisible DP-1, and focusing a window there hands the keyboard to a hidden
output that the plugin's watchdog takes straight back. So the focus goes through
`plugin:sc-niri-desktops focusWindow`, which switches workspaces first — the same verb
`focus-app` uses, for the same reason, recorded at length in `niri-focus-app.nix`. Its
REPLY decides the fallback, never its exit status: `noctalia-shell ipc call` exits 0 with no
shell running and exits 0 again on "Function not found.".

Verified live 2026-08-25: with focus on a Chrome window on DP-2 and Trading View parked on
the hidden workspace "2 - Trading", one jump switched DP-3 to that workspace and landed on
the Trading View window. The desktop was restored to its exact prior state afterwards
(DP-3 back on "1 - Main" with lane 7 active, focus back on the Chrome window).

## The walk

Repeat presses go older, Shift goes back toward the newest, and both clamp instead of
wrapping — leaning on the chord parks you on the oldest resolvable notification rather than
cycling forever. Two seconds of quiet ends the walk, so the next press is a fresh jump to the
newest. Targets are deduped by WINDOW, not by record: five notifications from one terminal
are one place to go, and without the dedup a walk would spend five presses standing still.

`notify-jump state` is the passive probe — the resolved walk, the tier each target matched
on, and every record that resolved to nothing with the reason. `notify-jump --dry-run`
resolves and reports without focusing anything.

## Role-gated, not host-flipped

Options live at `my.desktop.niri.notificationJump` (`ignoreApps`, `appIdMap`), both inert
empty, but there is no enable flip and the host sets nothing. This is a feature of the niri
desktop rather than a patch of somebody else's code — nothing upstream can move under it and
there is no prior behavior to roll back to — so it follows `niri-focus-app.nix` and
`niri-screencapture.nix` in gating on `my.roles.graphical` and niri, not on a host option.

## The chord itself, measured

`ydotool key 125:1 56:1 15:1 15:0 56:0 125:0` with focus on a Chrome window on DP-2 moved
focus to the Ghostty window that had sent the last notification. That is the whole stack in
one press — xremap's grab, niri's bind matcher, the spawn, the recorder's file, the ladder,
and the plugin's focus — and it is the layer the CLI tests cannot reach. ydotool rather than
`wtype`, which never reaches the matcher (see the keybinds subsystem).

## Open

- **The cheatsheet was refreshed but not eyeballed.** `plugin:keybind-cheatsheet refresh`
  was called after the bind edit, as the keybinds subsystem requires; nobody has opened
  `Mod+Shift+Slash` to confirm the two entries render under Focus & Move.
- **Thunderbird calendar reminders are still unseen**, the same open item the routing doc
  carries. When one does fire it should resolve on the app-name tier; Thunderbird is one
  window, so the pid tier buys nothing there.
- **A short-lived sender that sends no `sender-pid` hint could race the bus lookup** and land
  a record with an empty chain, which degrades that record to the app-id tiers. Not observed:
  libnotify's hint covers exactly the short-lived case, and every hint-less sender seen so far
  is a long-running app whose connection stays open.
- **The recorder sits UPSTREAM of the daemon**, so a notification suppressed by a Noctalia
  rule or arriving during do-not-disturb is still recorded and still jumpable. Correct as a
  default — the event happened either way — but worth knowing before reading it as a bug.
- Notifications carrying a `default` action (Ghostty sends one) are not invoked. Doing so
  would let the app pick the tab or message inside the window, but the action only exists
  while the notification is still open, so it can only ever be a bonus on a fast press and
  never the mechanism. Untried.
