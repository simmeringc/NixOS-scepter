# 2026-08-18_keybind-stack.md: every layer between a keypress and an action

_Snapshot: 2026-08-18. Status: **lock moved to `Mod+Shift+L`, LIVE and verified in the
sheet; cheatsheet regrouped, LIVE (fc8900c); Caps+Z dictation trigger and the Escape
restore LANDED, NEED A SWITCH (a3009c0, 676d200).** Subject:
`input/mac-keys.nix`, `desktop/niri/config.kdl` `binds{}`,
`ai/voxtype/` (`config.toml`, `ptt-watcher.py`),
`desktop/niri/noctalia-keybind-cheatsheet.nix`, `desktop/niri/fullscreen-focus/`. The
fullscreen evidence lives in
`subsystems/window-management/2026-08-13_gaming-keybind-isolation.md`; this document is
the map of the whole input stack, which no single module header holds._

## The stack, in processing order

| # | Layer | Role | Where |
|---|---|---|---|
| 1 | Physical boards | NuPhy Air75 V3, compx Teevo Terra Pro | — |
| 2 | xremap | The ONLY grabber (EVIOCGRAB on every keyboard). modmap first, whole keys: Caps→Hyper, RightCtrl→F13. Then keymap, chords: Super-c→Ctrl_L-c and friends, app-aware over niri IPC | `input/mac-keys.nix` |
| 3 | niri `binds{}` | compositor chords | `desktop/niri/config.kdl` |
| 4 | Focused app | whatever falls through | — |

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
| Mod+key | The core: open (Return/E/Space), window (Q/F/R/Minus/Equal), focus (arrows/Home/End), lanes 1-9/Page, overview (D) |
| Mod+Shift+key | The variant of the bare chord: move not focus, browser (Return), reopen (T), heights, cheatsheet (Slash) - plus both session-enders, quit (E) and lock (L) |
| Mod+Ctrl+key | Window micro-ops relocated off C/V/Space collisions (center, expand, float-switch) |
| Mod+Alt+key | Desktops 1-9, N/Q/R — plus clipboard history on C, the one neighbor |
| Mod+Alt+Shift+key | Move window to desktop 1-9 |
| Hyper+key (Caps held = Mod+Ctrl+Alt+Shift) | Capture ladder 1-6, lane ops N/R/Q, tools E/P |
| Alt+key | Switchers (Tab, Grave) and the word-nav rewrites (arrows) |
| Super+letter (xremap keymap) | The mac clipboard set C/V/X/A/Z(+Shift), browser brackets. Ghostty exempt |

Free and reserved: Mod+C/V/Shift+V deliberately unbound (they are the paste layer),
Mod+W free since the close moved to Q, Mod+L free since lock moved to Mod+Shift+L
(2026-08-18) - a session-ender belongs beside quit rather than one key from a typo, and
an untranslated Cmd+L fell through to it, so a browser address-bar reflex locked the
machine. Leave Mod+L unbound. The fall-through itself is by decision (no browser-scoped
keymap, Mod stays purely the niri key), so an unclaimed chord is the whole fix.

## Dictation triggers, and the rule that settled them

Voxtype's config takes exactly ONE key. Everything else drives the daemon through
`voxtype record start/stop` from the watcher.

| Trigger | Mechanism | In a fullscreen app |
|---|---|---|
| Right Ctrl | modmap → F13 → voxtype's listener | **works — the only one** |
| Caps+Z | ptt-watcher (4 left mods + Z on xremap's device) | stopped |
| Middle mouse, 0.25 s hold | ptt-watcher | stopped |
| Escape | **nothing — plain Escape again** (676d200) | — |

**The rule: a modmap trigger is only right when the key's native meaning has to DIE.**
Right Ctrl's did — unremapped it asserts Ctrl during every hold and crouches in games.
A key anyone still needs stays normal and triggers via the watcher, which is possible
exactly because holding it is a no-op (Hyper+Z is bound by nothing; a short middle
click is under the threshold). Three modmap candidates died proving this: Grave (the
in-game console, markdown, shell), Escape round one (2f7579d), Escape round two
(2e3985c → 676d200, one day: it taxed every bare-Escape habit — popups, fullscreen
video, the overview, TUIs).

Known cost of never grabbing: the focused app still sees Hyper+Z during dictation
(unbound today — check with wev if an app misreads it as redo), and Caps+RightCtrl now
records (Hyper+F13, harmless) instead of emitting the deleted real-escape rule's Esc.

## What fullscreen changes

One honest signal (window = its output's logical size, or `^steam_app_`), three levers,
no mode flag to desync (`desktop/niri/fullscreen-focus/`):

- niri swaps to the cut-down bind set: exit fullscreen, overview on **Hyper+D** (not
  Mod+D), the three volume keys. No capture inside a game.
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
  a quote; use backticks. The trap and the seven real headers are documented at the top
  of `binds{}`, and `Mod+Ctrl+Shift+Slash` keeps niri's flat overlay as the
  zero-dependency fallback.

Push-to-talk holds cannot appear in the sheet (they are not binds); the dictation
comment in `binds{}` is where they are written down.

## Testing keybinds

- Fire chords with `ydotool` (uinput, enters the real pipeline). `wtype` never reaches
  niri's bind matcher and reads as a false negative.
- The watcher cannot hear ydotool by design (feedback exclusion), so chord-trigger
  tests need the physical board.
- Never test-fire `voxtype record start` while dictation is in use: output mode is
  paste, and a test recording pastes whatever the mic heard into the focused window.

## Open

- **The switch**, which activates everything pending at once: Escape back to normal,
  Caps+Z live, `voxtype-ptt-watcher` replacing `voxtype-middle-ptt`. Then verify: tap
  Escape (cancels, never records), hold Caps+Z and talk, hold Right Ctrl and talk,
  middle-hold still works, and a Steam game gets Right Ctrl only.
- wev pass on Hyper+Z in the browser and editor: confirm nothing reads it as redo.
- The mouse triggers still have no movement-cancel; revisit if a middle-drag bites.
