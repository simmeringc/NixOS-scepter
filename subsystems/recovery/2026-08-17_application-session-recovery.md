# 2026-08-17_application-session-recovery.md: the layer this subsystem does not cover

_Snapshot: 2026-08-17. Status: one keybind landed (`01b81e6`), nothing else built; that
keybind was removed again later (see the keybind section). Subject:
recovery that happens INSIDE an application rather than in the compositor. Companion to
[2026-08-16_session-recovery-plan.md](2026-08-16_session-recovery-plan.md), which covers the
desktop layer and stays the plan of record for it. Read that one for `wslayout`; read this
one for why turning `wslayout` off did not break anything in Firefox._

_Amended 2026-08-23: **Firefox was removed and its profile deleted**
(`subsystems/browsers/2026-08-23_chrome-only.md`). The incident, the reasoning about which
layer owns tab history, and the `mozlz4` format spec all stand as record. Both candidate
items A1 and A2 are VOID — see the note at each. The general finding is the durable part
and it transfers to Chrome unchanged: **an application's own session history is the
application's to restore, and no compositor-level session tool can substitute for it.**_

## The incident

A Firefox window holding 19 tabs, 11 of them YouTube, was closed at 16:13:54. Cmd+Shift+T
did nothing. Given that `my.desktop.niri.sessionRecovery` had been turned off the day
before, and that turning it off removed a bind on that exact letter, the obvious conclusion
was that the two were connected.

They were not. Three things were true at once and only the third was a defect.

1. **Wrong layer.** `sessionRecovery` restores niri workspace layouts: which window sits on
   which lane, at what proportion. It has never had anything to say about state inside an
   application, and it structurally cannot: Wayland has no session protocol through which a
   compositor could ask a client what it is holding. What is inside a window is the
   application's business, and recovering it is the application's job. Firefox's tab history belongs to Firefox, lives in Firefox's own session
   store, and was intact the entire time. The window was recovered from it with no code
   involved.
2. **Wrong chord.** Firefox keeps two undo stacks, one for tabs and one for windows.
   Ctrl+Shift+T reopens a tab and cannot reopen a window no matter how many times it is
   pressed. A closed window goes only into the window stack, reachable by Ctrl+Shift+N or
   History > Recently Closed Windows. So the chord being reached for was the wrong one even
   in the version of events where it worked.
3. **Genuinely missing.** `input/mac-keys.nix` mapped Super+C/V/X/A/Z and two Shift
   variants and nothing else, so Super+Shift+T fell through unclaimed. niri does not bind
   it, Firefox does not bind it, so the keypress went nowhere. Absent, not broken, which is
   indistinguishable from broken at the keyboard.

The lesson is the first point, not the third. **The subsystem is named `recovery/` and
covers one of three layers.** That name over-promises, and it cost real time here: an hour
of the wrong diagnosis was spent on a mechanism that was working correctly and was never
involved.

## The three layers

Worth stating once, because the confusion above is going to recur otherwise.

| layer | recovers | mechanism | state today |
| --- | --- | --- | --- |
| Compositor | which windows on which lane, and their geometry | `wslayout`, this subsystem | **OFF** since 2026-08-16 |
| Application | tabs, documents, buffers, undo stacks | each application's own session store | works, untouched, undocumented until now |
| Work | what you were actually doing | `claude --resume`, git, files on disk | works, and is the layer that matters most |

The workspace plan already made the arrangement-versus-work distinction and concluded that
work recovery mostly happens without this subsystem. The application layer is the piece
that argument skipped, and it is the one that carries the most state by far. Nineteen tabs
are more of a working session than any lane arrangement is.

None of these three can substitute for another. Turning the compositor layer off does not
weaken the application layer, which is the whole finding here.

## Where Firefox keeps it, measured 2026-08-17

_This path no longer exists; it was deleted with the browser on 2026-08-23. Kept because the
relocation is the non-obvious part and the same trap catches anyone reading an old guide._

The profile was at **`~/.config/mozilla/firefox/p8nq5i2k.default`**, not `~/.mozilla/firefox`.
Note that `~/.mozilla` existed and was empty of profiles, so the obvious first guess is a
dead end that looks like a missing profile. `profiles.ini` in the XDG path is authoritative.

Inside `sessionstore-backups/`:

| file | what it is |
| --- | --- |
| `recovery.jsonlz4` | the live session, rewritten every few seconds while Firefox runs |
| `recovery.baklz4` | the previous write of the above |
| `previous.jsonlz4` | the last cleanly closed session |
| `upgrade.jsonlz4-<buildid>` | a snapshot taken at each Firefox version bump |

`recovery.jsonlz4` is the one to read while Firefox is running, and it holds the closed
stacks as well as the open windows. Closing a window does not write a separate file.

**The format is mozlz4, which no standard tool reads.** Eight-byte magic `mozLz40\0`, a
four-byte little-endian uncompressed size, then a raw LZ4 *block*. Not LZ4 frame format, so
the `lz4` CLI refuses it, and `python -m lz4` is not installed anyway. A pure-python LZ4
block decoder is about 40 lines (token byte, 15-means-continue length encoding, two-byte
little-endian back offset, byte-wise overlapping copy) and that is what was used here.
Worth committing as a tool if this is ever needed under time pressure again; see A2.

The interesting keys in the decoded JSON are `windows[]` (open, each with its own
`_closedTabs`) and `_closedWindows[]` (closed, most recent first, each with `closedAt` in
epoch milliseconds).

**What was retained at the time of the incident:** 4 closed windows and, in one open
window, 24 closed tabs. Nothing in the profile's `prefs.js` sets any
`browser.sessionstore.*` pref, and `browsers/firefox.nix` (since deleted) set none either.
So those depths
are whatever the shipped defaults are, measured rather than chosen. If the depth ever
matters, it has to be declared rather than discovered.

## The keybind, and the collision it creates

Landed as `01b81e6`, job 5 in `input/mac-keys.nix`:

| chord | sends | reopens |
| --- | --- | --- |
| Super+Shift+T | Ctrl+Shift+T | last closed tab |
| Super+Shift+N | Ctrl+Shift+N | last closed window |

Both, not just the one asked for, because mapping only the tab chord leaves the case that
prompted this still unfixable from the keyboard.

**The trap, and it is load-bearing.** The workspace plan's "how to turn it back on" section
says the `Mod+Shift+T` bind has to go back into `config.kdl`. That instruction is now
wrong, and following it will produce a bind that looks correct and does nothing.
`mac-keys.nix` runs xremap, which grabs the keyboards at evdev level and therefore acts
*before* the compositor sees anything; its own header documents this for the bracket keys
in job 4. Super+Shift+T is now rewritten to Ctrl+Shift+T upstream of niri, so a
`Mod+Shift+T` bind would never fire. The single exception is ghostty, which job 2 excludes
from the remap by app-id, so the bind would fire in a terminal and nowhere else, which is
the worst of the available outcomes.

If `sessionRecovery` comes back, give its reopen-window action a chord that is not T. That
note is repeated in the workspace plan at the point where a reader would act on it.

_Amended 2026-09-04: job 5 was removed ("deliberately absent" in the `mac-keys.nix`
header), so the trap above no longer exists: Super+Shift+T reaches niri, and `Mod+Shift+T`
is the live desktop reopen (`config.kdl`, `wslayout undo`). The table records what
`01b81e6` did; the chord now reopens the last closed window, not the last closed tab._

## Candidate items

Nothing here is committed. Ordered by cost.

**A1. ~~Decide whether Firefox reopens the previous session on start.~~ VOID 2026-08-23**,
with the browser. The question itself survives the move and is worth asking again of Chrome,
which keeps the equivalent in `Sessions/` inside its profile and has its own "Continue where
you left off" setting. Whether that is declarable through Chrome's managed-policy engine, or
is profile-only UI state, has not been checked.

**A2. ~~Commit a mozlz4 reader.~~ VOID 2026-08-23.** There is no `recovery.jsonlz4` left to
read: the profile was deleted with the browser. The format spec above is kept because it
cost real work to establish and is the only place this repo records it. Chrome's session
files are a different format entirely (SNSS), so a Chrome equivalent is new work, not a
port.

**A3. Name the three layers in the README's subsystem entry.** The one-line index currently
describes `recovery/` as "carrying a desktop session across a reboot", which is accurate and
is also what produced the wrong diagnosis. Say which layer it is, and say the other two
exist.

**A4. Audit the other applications that hold a session.** Zed buffers, Obsidian lane,
ghostty. Each has its own store and its own defaults, and none of them is written down. Only
worth doing if A1 turns up something.

**A5. If `sessionRecovery` returns, pick a non-colliding chord.** See the trap above. This
one is free and only has to be remembered at the right moment, which is why it is written in
two places. _2026-09-04: moot; the collision went with job 5, and `Mod+Shift+T` is the
reopen chord._

## What this does not change

The workspace plan stands as written. Its five verified defects are real, R1 plus R2 is still
the honest minimum, and nothing here argues for turning the compositor layer back on. The
only correction it takes is the `Mod+Shift+T` instruction, which is amended in place.

## Sources

- The incident itself, 2026-08-17: `_closedWindows[0]`, 19 tabs, `closedAt` 16:13:54,
  recovered from `recovery.jsonlz4` while Firefox was still running.
- `~/.config/mozilla/firefox/p8nq5i2k.default/`: profile location, `prefs.js` (no
  sessionstore prefs set), and the `sessionstore-backups/` contents listed above.
- `modules/features/input/mac-keys.nix`: the five xremap jobs, the ghostty exemption, and
  the header note that xremap acts before the compositor, which is what makes the collision
  real.
- `modules/features/browsers/firefox.nix`: set policy and one extension, no prefs. **Deleted
  2026-08-23**; cited here as it stood at the time of the incident.
- `modules/hosts/nixos-scepter.nix`: `my.desktop.niri.sessionRecovery.enable = false`, and the
  comment pointing at the workspace plan.
- Firefox 153.0.3 as shipped by nixpkgs. Its `omni.ja` uses Mozilla's optimized jar layout,
  which standard zip readers reject, so pref *defaults* could not be confirmed from the
  package here. Everything above is measured from the profile instead, and A1 is written as
  a test rather than an assertion because of it.
