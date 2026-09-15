# 2026-08-18_keybind-stack.md: every layer between a keypress and an action

_Snapshot: 2026-08-18, amended 2026-08-19, 2026-08-25, 2026-09-04 and 2026-09-15. Status: **lock moved to
`Mod+Shift+L`, LIVE and verified in the sheet; cheatsheet regrouped, LIVE (fc8900c); Caps+Z
dictation trigger and the Escape restore LIVE and verified after the switch (a3009c0, 676d200);
Hyper+Z was SWALLOWED by a niri bind (1c127e8) after it backgrounded terminals for a day, then
RETIRED 2026-08-19 with the dictation move to Alt+Grave, so `config.kdl` carries no Hyper+Z
bind today (the swallow shape lives on under the dictation chords, which moved again on
2026-09-15 to Ctrl+Grave and Ctrl+Shift+Grave).
The sheet is COMPLETE as of 2026-08-19: the keys that are not niri binds are documented in
`keybinds-below-niri.kdl`, verified in the panel, and the whole stack now has one window.**
Subject:
`input/mac-keys.nix`, `desktop/niri/config.kdl` `binds{}`,
`ai/voxtype/` (`config.toml`, `ptt-watcher.py`),
`desktop/niri/noctalia-keybind-cheatsheet.nix`, `desktop/niri/fullscreen-focus/`. The
fullscreen evidence lives in
`subsystems/window-management/window-behavior/2026-08-13_gaming-keybind-isolation.md`; this document is
the map of the whole input stack, which no single module header holds._

## The stack, in processing order

| # | Layer | Role | Where |
|---|---|---|---|
| 1 | Physical boards | NuPhy Air75 V3, compx Teevo Terra Pro | — |
| 2 | xremap | The ONLY grabber (EVIOCGRAB on every keyboard). modmap first, whole keys: Caps→Hyper, RightCtrl→F13. Then keymap, chords: Super-c→Ctrl_L-c and friends, app-aware over niri IPC | `input/mac-keys.nix` |
| 3 | niri binds, in **two** config nodes | compositor chords. **A bound key is CONSUMED — never forwarded to any client**, which makes this the only layer that can hide a chord from every app at once | `desktop/niri/config.kdl` |
| 4 | Focused app | whatever falls through | — |

**Layer 3 is not only `binds{}`** (learned 2026-08-25, the hard way). niri 26.04 ships a
most-recently-used window switcher of its own in a top-level `recent-windows` node that
carries a **second `binds` block**, with its own actions (`next-window` /
`previous-window`) and its own defaults — Alt+Tab and Alt+Shift+Tab until this repo moved
them to Mod+Tab. Consequences, each of which cost real time before it was understood:

- **Editing `binds{}` cannot unbind those chords.** Alt+Tab was deleted from `binds{}` on
  2026-08-22 and kept working for three days, because it had never been there.
- **The cheatsheet parses binds blocks, so it silently listed neither.** It does now, and
  by accident of implementation rather than design: the parser opens a block on any line
  that *trims* to `binds {`, so the nested one is read too.
- **Reading the niri binary for the feature name finds nothing.** Its UI strings are split
  for mnemonic highlighting (`S` + `cope:`, `A` + `ll`, `W` + `orkspace`), and there is no
  "switcher" literal anywhere. `niri validate` against candidate node names is the
  reliable way to discover config surface; guessing at strings is not.
- The general rule this leaves behind: **before concluding a chord is unbound, check that
  the compositor has only one place to bind it.** A niri release can add another.

Beside the stack, not in it: two READ-ONLY evdev taps that consume nothing. Voxtype's
own listener holds F13; `ptt-watcher.py` reads xremap's *virtual* device (the physical
boards are silent under the grab) plus the mice. Removing xremap therefore changes what
the taps hear, not just what apps see.

Two mechanical facts drive every design choice below, both paid for the hard way:

- **A modmap holds, a keymap taps.** modmap output tracks the physical press/release;
  keymap "press and release keys right away" (upstream README). So a chord can never
  feed a hold-to-talk key: chord→F13 hands voxtype a zero-length press.
- **A modmap output never re-enters the modmap**, and taps never consume. An unremapped
  trigger key keeps doing its day job for the whole hold.

## The chord namespace

Who owns which modifier layer. A new bind goes in its layer or it will collide;
`exact_match` on every xremap keymap rule is what keeps the layers from bleeding into
each other (Super-c does not swallow Mod+Ctrl+C).

| Layer | Owner |
|---|---|
| Mod+key | The core: open (Return/E/Space), window (Q/F/R/Minus/Equal), focus (arrows/Home/End), cycle the app's windows (Grave), lanes 1-9/Page, overview (D), recent windows (Tab, niri's own switcher — see layer 3 above) |
| Mod+Shift+key | The variant of the bare chord: move not focus, cycle backwards (Grave), browser (Return), reopen (T), heights, cheatsheet (Slash) - plus both session-enders, quit (E) and lock (L), the clipboard walk back one entry (C), and the named-app openers M/B/O (mail, charts, notes - see below) |
| Mod+Ctrl+key | Window micro-ops relocated off C/V collisions (center, expand), window menu of this workspace (Space) |
| Mod+Alt+key | Workspaces 1-9 and 0 for the tenth, N/Q/R — plus clipboard history on C, the global window menu (Space), and the text LINE ops: start/end of line (arrows), delete to line start/end (BackSpace/Delete) |
| Mod+Alt+Shift+key | Move window to workspace 1-9 (0 for the tenth), the clipboard walk forward one entry (C), and select to start/end of line (arrows) |
| Hyper+key (Caps held = Mod+Ctrl+Alt+Shift) | Capture ladder 1-6, lane ops N/R/Q, tool E (P left 2026-08-23 with the PiP size keys; the Z swallow was retired 2026-08-19 with the Alt+Grave move, see below) |
| Alt+key | The quick switcher (Tab, Shift+Tab — ours, the strip as pages; it held these chords in 2026-08-19's design too, lost them 2026-08-22, and took them back 2026-08-25) and the text WORD ops: word left/right (arrows), select word left/right (Shift+arrows). Grave and Shift+Grave carried dictation from 2026-08-19 to 2026-09-15 and are unbound again |
| Ctrl+key | Dictation, and nothing else: Grave holds to talk, Shift+Grave latches until Escape (2026-09-15, moved off Alt). The only bare-Ctrl chords this config claims, and the swallow is total — Ctrl+` and Ctrl+Shift+` reach no client at all. Affordable because nothing installed here binds either; check that before adding a program that does (it is the VS Code / JetBrains terminal toggle) |
| Super+letter (xremap keymap) | The mac clipboard set C/V/X/A/Z(+Shift), browser brackets. Ghostty exempt |

**Text traversal is a two-rung ladder, and CTRL IS NOT A RUNG.** Alt moves by word,
Mod+Alt moves by line, Shift extends the selection on either, and the line-wise deletes
sit on the line-wise modifiers (Mod+Alt+BackSpace, Mod+Alt+Delete). The line jumps lived
on Alt+Shift until 2026-08-25, which cost the word-wise selection and put two unrelated
meanings on one modifier; Mod+Alt is both free and the nearest chord to the macOS
original, since Cmd+arrow itself is niri's column focus.

Ctrl+Alt was the other candidate and is the one to keep refusing. These rules carry NO
app filter, so a Ctrl+Alt+arrow grab shadows that chord in every program at once, and
Ctrl is the modifier applications reserve. Plain Ctrl+arrow is left alone for the same
reason from the other direction: it is not a bind of ours at all, it is what GTK, Qt,
readline and every browser implement natively, and it is the exact chord Alt+arrow is
rewritten INTO. It looking like a duplicate of Alt+arrow is the rewrite working.

Mod+Shift+C is the one claim INTO the paste layer, and it is safe because nothing
translates it: the xremap keymap rewrites Super+C and Super+Shift+V but never
Super+Shift+C, ghostty binds the other three chords and not this one, and no browser uses
it (their inspector is Ctrl+Shift+C). It walks the clipboard history back an entry per
press, Mod+Alt+Shift+C unwinds it, and Cmd+V pastes whatever the walk landed on
(desktop/niri/niri-clipboard-step.nix). Filing the forward key under Mod+Alt+Shift rather
than beside it keeps the popup family together: Mod+Alt+C opens the history, so the Alt
chords are the clipboard's.

Free and reserved: Mod+C/V/Shift+V deliberately unbound (they are the paste layer),
Mod+W free since the close moved to Q, Mod+L free since lock moved to Mod+Shift+L
(2026-08-18) - a session-ender belongs beside quit rather than one key from a typo, and
an untranslated Cmd+L fell through to it, so a browser address-bar reflex locked the
machine. Leave Mod+L unbound. The fall-through itself is by decision (no browser-scoped
keymap, Mod stays purely the niri key), so an unclaimed chord is the whole fix.

Mod+Shift+Grave was the second instance of that, claimed 2026-08-19: unbound it reached
the focused app as a shifted backtick and apps acted on it. It now carries the backward
half of the Cmd+backtick cycle, so one bind is both the fix and the feature.

### Openers: three keys make a window, four travel to one (2026-08-25)

Every bind in Apps & Launchers is titled `Open X`, and for four of them that is not what
the key does. The split is not a policy this repo set; it is the app's own single-instance
behavior showing through, and it is worth having in one place because the titles hide it.

| Key | Target | Second press, app already running |
|---|---|---|
| `Mod+Return` | ghostty | another window |
| `Mod+Shift+Return` | brave | another window |
| `Mod+E` | dolphin | another window (the one row here never measured) |
| `Mod+Shift+M` | Thunderbird | travels to the running one |
| `Mod+Alt+Shift+M` | Fastmail (brave `--app`) | travels to the running one |
| `Mod+Shift+B` | TradingView | travels to the running one |
| `Mod+Shift+O` | Obsidian | travels to the running one |

**Exactly one row is a decision, and it is Fastmail.** Thunderbird, TradingView and
Obsidian each refuse a second instance on their own — the loser of
`requestSingleInstanceLock()` exits without ever making a window — so `focus-app`
restricts nothing there. It exists because those apps also never tell the compositor they
were re-activated, which made the key look dead. Only Fastmail is a Chromium `--app`
window, which WOULD open a second one, and `--no-relaunch` is this repo saying no. Even
that is scoped to the chord: `comms/fastmail.nix` still ships a desktop entry, so the
launcher opens a second Fastmail window whenever one is wanted.

**`--gtk-single-instance=false` on `Mod+Return` is not the mirror of that**, though it
reads like it. A single-instance ghostty serves multiple windows from one process, so the
flag changes process identity, not window count. It is there for session restore
(`workspace-layout/`), which needs one pid and one argv per window, and so that `-e CMD`
lands in the new window.

**Travelling is not "one window" either.** `focus-app` picks the most recently focused
window matching the app_id, so a Thunderbird compose window or an Obsidian pop-out is
reached like any other; the key declines to CREATE a second top-level window, it does not
police them.

## Dictation triggers, and the rule that settled them

Voxtype's config takes exactly ONE key. Everything else drives the daemon through
`voxtype record start/stop` from the watcher.

| Trigger | Mechanism | In a fullscreen app |
|---|---|---|
| Right Ctrl | modmap → F13 → voxtype's listener | **works — the only one** |
| Caps+Z | ptt-watcher (4 left mods + Z on xremap's device), chord swallowed by a niri bind | stopped — and unswallowed, see below |
| Middle mouse, 0.5 s hold | ptt-watcher | stopped |
| Escape | **nothing — plain Escape again** (676d200) | — |

**The rule: a modmap trigger is only right when the key's native meaning has to DIE.**
Right Ctrl's did — unremapped it asserts Ctrl during every hold and crouches in games.
A key anyone still needs stays normal and triggers via the watcher, which is possible
exactly because holding it is a no-op — but "no-op" has to be *made* true, not assumed:
Hyper+Z looked free and was not (below), and it only is now because a niri bind eats it.
A short middle click is genuinely free, being under the threshold.
Three modmap candidates died proving the rule: Grave (the
in-game console, markdown, shell), Escape round one (2f7579d), Escape round two
(2e3985c → 676d200, one day: it taxed every bare-Escape habit — popups, fullscreen
video, the overview, TUIs).

Known cost of never grabbing: the focused app still sees the trigger during the hold. Also
harmless-but-note: Caps+RightCtrl now records (Hyper+F13) instead of emitting the deleted
real-escape rule's Esc.

### Hyper+Z was read as Ctrl+Z, and why that was never a terminal bug

"Unbound today" was wrong, and it cost a day. **Caps is not a key — it is four keys.** The
modmap holds a real Ctrl (plus Alt, Shift, Super) for the whole chord, so any app whose
matcher asks *"is ctrl down and is the key z?"* rather than *"is the modifier set exactly
{ctrl}?"* answers yes. Nothing converts the chord; a loose matcher simply never looks past
the ctrl bit. Claude Code did exactly that and backgrounded itself on every dictation into a
terminal.

The terminal adds one hop, since a pty carries bytes and not key states. Measured out of
Ghostty:

| chord | legacy | Kitty protocol |
|---|---|---|
| Hyper+Z | `ESC[122;8u` | `ESC[122;16u` |
| plain Ctrl+Z | `0x1a` | `ESC[122;5u` |

`122` is `z`; the number after it is a modifier bitmask (1 + shift 1 + alt 2 + ctrl 4 +
super 8). **No bare `^Z` is ever sent**, so the tty driver and SIGTSTP were never involved —
the reading happened inside the app, above the bytes. Ghostty itself matches modifiers
exactly and was innocent.

**The swallow belongs at layer 3, and only there.** `Mod+Ctrl+Alt+Shift+Z repeat=false
allow-inhibiting=false { spawn "true"; }` — niri consumes a bound key and never forwards it,
so no client can do the loose match, while the watcher still hears the chord because it taps
evdev *below* the compositor. niri needs an action and has no no-op, hence `spawn "true"`;
`repeat=false` forks once per hold and the key stays consumed for the whole hold anyway;
`allow-inhibiting=false` stops a client with a shortcut grab taking it back. Plain Ctrl+Z has
a different modifier set, misses the bind, and passes through untouched.

_Amended 2026-09-04: the Hyper+Z bind itself is gone, retired 2026-08-19 with the Alt+Grave
move; the same swallow shape now carries the dictation chords. Amended 2026-09-15: those
chords moved onto Ctrl, so the two swallow binds read `Ctrl+Grave` and `Ctrl+Shift+Grave`;
Alt+Grave and Alt+Shift+Grave are unbound and fall through to the focused app again._

**Layer 2 cannot do this job** even though it is the grabber: `ptt-watcher.py` reads the
chord off xremap's *own virtual device*, so an xremap rule that consumed it would take
dictation with it. The swallow has to sit above the watcher's tap and below every app, and
niri is the only layer that is both.

**The fullscreen gap is accepted, not patched.** The cut-down bind set omits this bind, so a
fullscreen app sees the chord again. A per-app Ghostty `ctrl+alt+shift+super+z=ignore` shipped
for an hour (3cecc25) and was reverted (cdcd2a9) by decision: the fullscreen set stays small
and does not grow exceptions, and the watcher is stopped there anyway, so the chord does no
dictation in a fullscreen window either. **Do not re-add a per-app swallow** — if another app
misreads the chord, the answer is still layer 3.

## What fullscreen changes

One honest signal (window = its output's logical size, or `^steam_app_`), three levers,
no mode flag to desync (`desktop/niri/fullscreen-focus/`):

- niri swaps to the cut-down bind set: exit fullscreen, overview on **Hyper+D** (not
  Mod+D), the three volume keys, and the whole **Hyper+1..6 capture ladder**. The ladder
  was added because a game or a video is the case you most want capture for, and it does
  not widen the set in the way the set is kept small against: Hyper is four modifiers no
  game binds, and every capture bind is a bare `spawn` that never touches the window's
  state, so a stray press costs a notification rather than the game. Anything added here
  has to clear both tests. The dictation swallow still does not — that is the accepted gap
  above.
- `pauseUnits` stops `voxtype-ptt-watcher.service` — both watcher triggers die.
- The audio rule mutes the unfocused. Right Ctrl keeps dictating; it needs no unit.

## The cheatsheet is the documentation surface

`Mod+Shift+Slash`, the Noctalia keybind-cheatsheet plugin, reads `binds{}` from this
repo's working tree (out-of-store symlink), so a bind edit reaches it with no rebuild and
no switch. Three rules keep it honest, all learned 2026-08-18 (fc8900c, then the lock
move):

- **It parses once per shell start and caches the result**, in
  `pluginSettings.cheatsheetData` via `checkAndParse()` in the plugin's `Main.qml`.
  Opening the panel re-reads nothing. niri applies a bind edit on save, so from that
  moment the compositor and the sheet disagree, with no error anywhere: the lock move was
  live on the keyboard while the sheet still drew `Super+L`. Every bind edit therefore
  ends with `noctalia-shell ipc call plugin:keybind-cheatsheet refresh` (the panel's
  refresh button calls the same function) and a look at the sheet. It is a cache, not a
  view.
- **Sections are membership, not labels**: a bind sits under the question it answers.
  Apps & Launchers opens something; Windows acts on the focused window; Focus & Move
  reaches a different one (the switchers live there, not with the launchers); Overview
  & System is the session (lock lives there).
- **The parser trap**: any comment in `binds{}` containing `//` + optional `#` + a
  quoted phrase becomes a section header — a sentence quoting a CLI message birthed a
  phantom "Function not found." section holding eight binds. Never open a comment with
  a quote; use backticks. The trap and the eight real headers are documented at the top
  of `binds{}`, and `Mod+Ctrl+Shift+Slash` keeps niri's flat overlay as the
  zero-dependency fallback.

  **It happened a second time on 2026-08-25 and is now checked rather than remembered.**
  The Brave migration wrote a browser-generated app-id as `<browser> + "-" + host + "__" +
  "-" + profile dir`, the line WRAPPED, and `"__"` landed first on its line: a phantom
  section that took seven binds (Open Fastmail, Open Charts, App Launcher, both clipboard
  walks, clipboard history, the eyedropper). Nobody wrote a quote at the start of a line —
  the wrap did — which is why the rule above, correctly remembered, did not prevent it.

  `cheatsheet-check` (`desktop/niri/keybind-cheatsheet-check/`) reimplements the plugin's
  parser and fails on a quote-first comment with no hash, and on any bind that lands before
  a header. It runs two places: as a CLI over the LIVE config, which is the half that
  matters because a bind edit reaches niri with no rebuild; and as a build derivation over
  the repo's copy whose report installs to `share/keybind-cheatsheet/sections.txt`, so a bad
  comment fails `nixos-rebuild`. **The post-edit ritual is now `cheatsheet-check` and then
  the refresh IPC**, in that order. The enforced rule carries no list of section names — a
  header has a hash, a phantom does not — so adding a section needs no change to the check.

  Worth knowing why a check was needed at all rather than a look: every route to verifying
  the RENDERED sheet is closed. The panel never appears in a `grim` capture or in
  `niri msg --json layers` however it is opened, and its parse cache lives in
  `pluginApi.pluginSettings`, which noctalia-shell holds in memory and writes only at
  shutdown. And the failure is subtractive rather than loud: nothing errors, the binds
  render, just under a heading nobody wrote.

### Everything that is not a niri bind, listed anyway (2026-08-19)

A key that is not in a `binds{}` block could not appear in the sheet at all, and most of
this stack is not: push-to-talk is a hold, the mac layer is rewritten by xremap before
niri sees the chord, and the fullscreen exits live in a config swapped in at runtime.
Two of them arrived by accident — the dictation swallows *are* binds (Alt+Grave and
Alt+Shift+Grave then, Ctrl+Grave and Ctrl+Shift+Grave since 2026-09-15),
so their `hotkey-overlay-title` puts those triggers in the sheet for free — and the rest
were simply missing. A third kind turned up on 2026-08-25: keys that are only keys while
a surface is already open (the recent-windows scope row, `S` / `A` / `W` / `O`), which
could not be bound globally without eating four letters.

`desktop/niri/keybinds-below-niri.kdl` now documents them: an ordinary `binds{}` block
that niri never loads, holding Right Ctrl, the middle-mouse hold, the Escape that stops
the latch, all thirteen mac-layer chords, Caps→Hyper, the two fullscreen exits, and the
recent-windows scope row. The
plugin finds it without an include and without a line in `config.kdl`: after parsing
`config.kdl` it also tries `keybindings.common.kdl` beside it and skips it silently when
absent, so `noctalia-keybind-cheatsheet.nix` symlinks the repo file to that name. niri
loads exactly one file, `config.kdl`, so nothing in it can reach the compositor.

Two properties are the reason it is shaped this way rather than as no-op binds in
`config.kdl`, which was the obvious alternative:

- **Zero behavioral cost.** Inert `Mod+C` binds would be dead keys the moment xremap
  stopped, and neither a bare Right Ctrl nor a 0.5s middle-mouse hold can be written as
  a niri bind at any price.
- **Sections merge by name across files.** `config.kdl` gained a `Dictation` header over
  the two Grave swallows, and the five dictation keys now render as one section from two
  files. That makes eight headers in `config.kdl`, not seven.

Nothing checks that a line in it still matches the layer that implements it. A rule
changed in `input/mac-keys.nix`, `ai/voxtype/` or `fullscreen-focus/` has to be changed
there too, or the sheet starts lying with no error anywhere — the same failure mode as
the parse cache above, one layer up.

## Testing keybinds

- Fire chords with `ydotool` (uinput, enters the real pipeline). `wtype` never reaches
  niri's bind matcher and reads as a false negative.
- **The watcher DOES hear ydotool** — corrected 2026-08-19. The name-based feedback
  exclusion (`dotool`/`ydotool`/`keyd`/`virtual`) drops ydotool's own device, but xremap
  grabs that device and re-emits on the device called `xremap`, which the watcher watches
  deliberately. So a ydotool `58:1 44:1` really does start dictation, and a test recording
  really does paste the room into the focused window. Fire chord tests into a scratch
  window, never the one you are working in.
- **To prove what an app receives, measure the pty, not the symptom.** Rig: spawn
  `ghostty --title=<t> -e python3 <reader>` where the reader sets raw mode and `os.write`s
  every `os.read` straight to a log (see the encodings table above); focus it with
  `niri msg action focus-window`; fire with ydotool. Two traps that cost an hour — `cat`
  loses its buffer when `timeout` SIGTERMs it, and focus drifts out from under a spawned
  window, so re-verify `focused-window` immediately before firing. For a before/after,
  `ghostty --keybind=<chord>=unbind` gives a control window with any app-level swallow
  removed.
- Symptom-level checks need job control: `ghostty -e sh -c 'sleep 120'` is an ORPHANED
  process group, and the kernel discards stop signals sent to one, so Ctrl+Z looks broken
  when it is not. Use `bash -c 'set -m; sleep 987; read -r x'` and look for state `T`.

## Open

- The browser/editor pass on Hyper+Z is now moot for *damage* (niri consumes it), but it
  was never run, so it is unknown whether anything else was misreading it. Only matters
  again if the swallow is ever removed.
- Untested: whether any app misreads the OTHER Hyper chords the same loose way. The capture
  ladder and lane ops are all `spawn`, so niri consumes them too — the exposure is limited
  to a fullscreen app, same gap as Z.
- The mouse triggers still have no movement-cancel; revisit if a middle-drag bites.
- Right Ctrl inside a Steam game: unverified since the switch.

## Appendix (2026-08-19): the switcher went hold-to-cycle

**Superseded — kept as the record of a design that is gone.** The launcher-backed
hold-to-cycle switcher described here was retired on 2026-08-22, and window switching now
splits in two: `Mod+Tab` is niri's own recent-windows (recency), `Alt+Tab` is the plugin's
quick switcher (the workspace strip as pages). Read
`subsystems/window-management/2026-08-22_quick-switcher-rebuild.md` for what is true.
Nothing below describes current behaviour.

Alt+Tab is the GLOBAL window menu now (`>win`, the plugin's park-aware provider —
choosing a hidden window switches to its workspace first), Hyper+Tab the same menu scoped
to the current workspace (`>dwin`). With the chord held, Tab steps down, Alt+Shift+Tab
steps up, and releasing Alt commits the selection with no Enter — macOS Cmd+Tab
semantics, possible because the launcher's search input holds keyboard focus and can
see the Alt release that niri itself cannot
(switcher-cycle/launcher-cycle-session.patch). Alt+Shift+Tab was unbound and fell
through to apps before; now it is the reverse half of the cycle.

Amended later that night: the cycle arms on the FIRST press now, so a quick
tap-and-release commits the preselected neighbor immediately — classic Alt+Tab. As
shipped that morning, arming waited for a second Tab while held, and a plain tap left
you sitting in the menu, which read as the chord not switching at all. Typing still
filters; a tap faster than the launcher's keyboard grab degrades to the menu staying
open. The same night, Mod+Grave / Mod+Shift+Grave app cycling moved off the shell's
compositor model onto fresh one-shot `niri msg` queries per press: niri kicks
slow event-stream readers, the shell's C++ stream never reconnected, and the frozen
focus view made the chord re-focus the window already focused — a dead key for up to
the 10s liveness-poll interval. (The stream reconnects with backoff since 2026-08-19,
desktop/niri/quickshell-niri-reconnect/; the one-shot design stays, since a fresh
query per press needs no liveness assumption at all.)

Round two, same night, four corrections from live use. The menu now POPS both ways —
the shell's global animation flag is suppressed around the open (no per-panel switch
exists; the window also covers the late results resize), and the frequent closes
(commit, chord-toggle) go through the panel's closeImmediately(). Suppressing
animations across a normal close was tried first and left half-closed panels holding
an exclusive keyboard grab — "nothing can be focused" until a shell restart — so only
Escape keeps its short fade. The list is a WHEEL pinned to
stable id order (the shell model reorders itself across focus events, which made
forward-then-backward not return to the start) and laid out in the chord's direction,
so both chords target row 1 and the backward one no longer jumps to the bottom of the
list. Mid-session, the opposite chord reverses the wheel in place — re-anchored at the
current row, so the row below is the window you just came from — rather than moving
the highlight up. The highlight only ever travels down. The session anchors on a fresh `niri msg focused-window` one-shot probed at
chord entry — niri reports NO focused window while the menu is open, and the stale
model bit here too. And the nav keys work with Alt still held: their Alt-held variants
("Alt+Down", "Alt+Return", "Alt+Esc"…) are declared as Noctalia UI keybinds in
noctalia-keybinds.nix, so arrow-through, Enter and Escape all work mid-chord.

The same lists exist as STATIC menus: Mod+Alt+Space (every workspace) and Mod+Ctrl+Space
(this one) open the launcher prefilled with no cycle session, so nothing commits on a
modifier release — arrow through, Enter, Escape, type to filter, chord again to close.
Mod+Ctrl+Space displaced switch-focus-between-floating-and-tiling one Shift deeper, to
Mod+Ctrl+Shift+Space.

Alt+Grave's visual previews are unbound, redundant next to Mod+Grave / Mod+Shift+Grave
app cycling and the sessions above. Later the same day both chords went to dictation:
Alt+Grave holds to talk, Alt+Shift+Grave latches until a bare Escape, replacing Caps+Z
and its Hyper+Z swallow (the watcher's exact-modifier check keeps them apart; the niri
swallow binds keep them from the apps). Both moved again on 2026-09-15, to Ctrl+Grave and
Ctrl+Shift+Grave, leaving the Alt pair unbound. The switcher also opens preselecting the
neighbor of the focused window, so the first Tab of a held cycle already has somewhere
to land.
