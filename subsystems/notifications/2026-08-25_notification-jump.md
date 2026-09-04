# 2026-08-25_notification-jump.md: the chord that takes you to the sender

_Snapshot: 2026-08-25. Status: **BUILT, SWITCHED, AND VERIFIED END TO END** — the
resolution ladder against real traffic, the cross-workspace focus onto a parked workspace,
the round trip fired through the real input pipeline, a real click on a card, the interrupt
rule isolated below the chord, the cheatsheet entries confirmed by replicating its parser,
and the sealed bind set confirmed to exclude both chords. Subject: `desktop/niri/notification-jump/`
(`notification-jump.nix`, `notification-source-recorder.py`, `notify-jump.py`),
`desktop/niri/config.kdl` `binds{}`._

`Mod+Alt+Tab` goes to the window that sent the most recent notification, wherever it
lives — another lane, another workspace, another display — and **pressing it again puts you
back where you were**. `Mod+Alt+Shift+Tab` is the escape hatch for a burst of them: it goes
to the window the whole trip started from, unconditionally. This is the acting half of the
funnel: `2026-08-18_notification-routing.md` put every event in one place to be *seen*, and
this is how one gets *answered* without losing your place.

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

## The same chord brings you home

**Press it again and you are back where you were.** Answering a notification is a round
trip, not a departure, and a chord that only goes one way makes you pay for the trip by
finding your own way back. One hop out, one hop home, no history to walk.

The return fires only when all three hold: you are still standing on the window the jump
took you to, the anchor still exists, and **no newer notification has arrived since**.
That last one is the rule worth stating, because it decides the case that actually happens:
something interrupting while you are away is exactly when the chord should take you to IT
rather than home, so a fresh notification always outranks the return. Returning clears the
state, so the press after it jumps again.

There is deliberately no time limit. "Take me back" does not go stale — with nothing new to
show you, home is the only other thing the chord could mean, at two seconds or twenty
minutes.

This replaced a walk through notification history (older per press, clamped, 2 s to reset),
built first because Tab implies a walk. It was the wrong instinct: the thing you want after
answering a notification is your own work back, not the notification before last.

## `Mod+Alt+Shift+Tab` is the escape hatch, and the outranking rule is why it must exist

Under a burst — notifications arriving faster than you answer them — the plain chord
answers "jump" every single time. **Each press is individually correct and the aggregate is
a trap**: you end up several windows deep, the chord still pointing outward, and no trail
back. The toggle cannot rescue you from this, because the condition that would turn it
around is exactly the one a burst keeps falsifying.

So Shift goes to the ANCHOR, with **no conditions but that the window still exists** — not
"is a newer notification waiting", not "are you still standing where the jump left you".
Both of those are right for the plain chord and wrong here.

**The anchor survives the whole chain**, which is the part that makes it an escape rather
than one step back. A hop that begins where the previous hop landed inherits the anchor
instead of setting a new one, so home stays the window you were working in before any of it
— never one you were merely passing through on the way out. It is cleared when you return,
so the next trip anchors fresh.

Verified live: anchored on a terminal, one press landed on a window that had notified in the
meantime, focus was then moved elsewhere by hand (which is what a burst does to you, minus
the waiting), and `Mod+Alt+Shift+Tab` went straight back to the anchor. The chain and
no-condition rules were also isolated below the chord with hand-built state — a chained hop
keeps the original anchor, and a dead anchor refuses with a notice rather than guessing.

Targets are deduped by WINDOW, not by record, which still matters — five notifications from
one terminal are one place to go.

`notify-jump state` is the passive probe — the outstanding jump and where it would return
to, the resolved targets, the tier each one matched
on, and every record that resolved to nothing with the reason. `notify-jump --dry-run`
resolves and reports without focusing anything.

## Role-gated, not host-flipped

Options live at `my.desktop.niri.notificationJump` (`ignoreApps`, `appIdMap`), both inert
empty, but there is no enable flip and the host sets nothing. _Amended 2026-09-04: one
host-set switch exists now, `clickToJump` (an enable option in `notification-jump.nix`
gating the shell's click patch), set true in `nixos.nix`; the chord itself stays role-gated
as described._ This is a feature of the niri
desktop rather than a patch of somebody else's code — nothing upstream can move under it and
there is no prior behavior to roll back to — so it follows `niri-focus-app.nix` and
`niri-screencapture.nix` in gating on `my.roles.graphical` and niri, not on a host option.

## The chord itself, measured

The round trip, fired four times through `ydotool` from a Trading View window: press one
landed on the Ghostty window that had notified, press two came back to Trading View, press
three jumped out again, and `Mod+Alt+Shift+Tab` came back a second time. That is the whole
stack per press — xremap's grab, niri's bind matcher, the spawn, the recorder's file, the ladder,
and the plugin's focus — and it is the layer the CLI tests cannot reach. ydotool rather than
`wtype`, which never reaches the matcher (see the keybinds subsystem).

**The interrupt rule was measured separately, and had to be**, because it cannot be staged on
a live desktop: every attempt to make a third window notify mid-trip had that window take
focus as it opened, which ends the trip by the first condition rather than the third and
proves nothing. Driving the resolver directly with a hand-built state file isolates it —
`recordTs` equal to the newest record returns you home, `recordTs` one millisecond behind it
jumps to the new notification instead. The general shape, worth keeping: **when the desktop
will not hold still enough to stage a case, drive the layer below the chord and build the
state by hand.**

## Clicking the card does the same thing, and upstream's attempt is why it did not

Noctalia already tries this. `focusSenderWindow(appName)` runs when a clicked card has no
default action to invoke, and it fails in both of the ways this whole feature exists to
fix: it matches by app NAME, so it cannot separate seven Ghostty windows and takes whichever
the model lists first, and it focuses with a bare `focus-window --id`, **which cannot cross
a workspace** — the window sits on a lane parked on the invisible output, the focus lands
there, and the plugin's watchdog takes it straight back. Hence the report: clicking a card
does nothing, *especially when the thing is on another desktop*. Not a broken click. A click
that worked, aimed somewhere you cannot see, undone before you saw it.

So both call sites — the popup card and the history panel — now route to `notify-jump
click`: same ladder, same workspace-crossing focus, same anchor, so the escape hatch brings
you back from a click exactly as from a press. The `click` verb differs from the chord in
one way that matters: it resolves the ONE notification named by its timestamp, because a
click means *this* card and not the newest.

**Keyed on the notification id, not on `model.timestamp`.** Both call sites already hold the
internal id — they pass it to `invokeAction` on the line above — whereas `model` in the
history panel's nested MouseArea is a context property whose reachability is an assumption.
The service looks the id up in its own two models and reads the timestamp there, so nothing
has to be in scope at the call site.

Matching a card back to a recorded sender is by timestamp, with the summary only breaking
ties. **A summary mismatch demotes rather than vetoes**, because the card's text has been
through `processNotificationText()` — markup stripped, entities decoded — so it is not
byte-identical to what crossed the bus. Vetoing on it would break precisely the
notifications that bother to format themselves.

One defect this turned up, in code the chord had been using all day: **the round trip was
recorded even when the focus failed**, leaving both keys pointing at a window nothing ever
went to. `focus()` now reports whether it took the window, and a trip that never departed is
not written down.

### The first version of this was broken, and the test is what hid it

Upstream treats focusing the sender as a FALLBACK — it runs only when a card has no default
action to invoke — and the first patch kept that shape, replacing the fallback and leaving
the branch alone. **42 of 42 Ghostty notifications on this machine carry a `default` action.**
So every Claude-waiting-for-input card, the exact case this feature was built for, took the
action branch and never reached the jump. Trading View is 10 of 14. What was fixed was the
minority.

It passed every test because **`notify-send` attaches no actions**. Each probe fell into the
else branch and worked, while nothing a real sender emits did. A probe that does not carry
what the real thing carries proves nothing, and "verified end to end" on that basis was
wrong — the check that would have caught it costs one line: count how many of the last
hundred notifications carry the field the code branches on.

The fix is structural rather than conditional. The action still fires when there is one —
that is the app's business, and Ghostty uses it to select the right tab — but the branch
that could swallow the jump is dead (`if (false)`), so the jump always runs. **The app cannot
do our half anyway**: a Wayland `present()` with no activation token does not raise a window,
which is why invoking the action alone looked like nothing happening.

### Verifying the click

Verified by a real pointer, after the synthetic one failed. `ydotool mousemove --absolute`
does not address the compositor's logical coordinate space, so a scripted click could not be
aimed at the card at all (`grim -c` showed no cursor where it was sent). The check that
worked needs no pointer control: **clear the state file, put a card up, and let a human
click it** — nothing else writes that file, so its appearance IS the proof. It appeared 3.4
seconds after the card, carrying `anchor` = the Brave window the click came from and
`target` = the terminal that sent the notification, resolved on the pid tier. And because
the state is only written when `focus()` reports the window taken, its existence also proves
the plugin answered `ok` rather than the focus being quietly refused.

**That check was sound and still missed the bug above**, because the card it clicked was a
`notify-send` probe with no default action. The state file proves the click reached
`jumpToSenderWindow`; it says nothing about whether a card carrying an action would have.
Worth keeping as the shape of the mistake: a genuine end-to-end check, run against an input
that was not representative, reads exactly like a passing one.

## Neither chord fires inside a fullscreen seal

`fullscreen-focus` swaps niri onto a generated config that **strips the whole top-level
`binds{}` block** and appends an allowlist, so a bind is in the sealed set only by being
written into `fullscreen-focus.nix` — and these are not. The live generated file
(`$XDG_RUNTIME_DIR/niri-fullscreen.kdl`, built from a config.kdl that already carried both
chords) keeps exactly twelve keys: the two fullscreen exits, `Mod+D`, three volume keys, and
the six-key Hyper capture ladder. No `notify-jump`, no `Mod+Alt+Tab`.

That is the right answer on the merits, not just the default one. The sealed set's own test
for admitting a bind is "four modifiers no game binds, and a bare spawn that cannot touch
the window's state". These pass the second half and fail the first: `Mod+Alt+Tab` is two
modifiers away from chords games use, and a misfire mid-game does not cost a notification —
it **takes the screen away** and drops you on another window. That is the exact failure the
cut-down set exists to prevent.

## The cheatsheet, and a phantom section it was hiding

Confirming the entries render defeated four attempts: the panel never appears in a `grim`
capture, opened by `ipc call ... toggle` or by its own chord through ydotool, and
`niri msg --json layers` shows **no new layer surface** either — while the shell's log says
`Panel loaded for: keybind-cheatsheet`. Its parse cache lives in `pluginApi.pluginSettings`,
which is memory-only: `cheatsheetData` appears in `settings.json` solely as an empty
`defaultSettings` entry, so it cannot be read off disk. The quick-switcher work hit the same
wall the same day.

**Replicating the parser is the check that actually works**, and it is worth more than
looking anyway. The plugin's niri branch is about sixty lines of JS in its `Main.qml`: a
category regex (`/\/\/\s*#?"([^"]+)"/`), a bind regex, and a brace counter. Run the same
three against `config.kdl` and you get exactly what the sheet will show, per section, with
no shell involved. Doing that confirmed both chords parse into **Focus & Move** with their
titles intact — and turned up something looking at the panel would only have shown as
"Apps & Launchers seems short":

**A wrapped comment had invented a section called `__` that swallowed seven binds** (Open
Fastmail, Open Charts, App Launcher, and the four clipboard/eyedropper keys). The Brave
migration's comment explained a browser-generated app-id as `<browser> + "-" + host + "__"
+ "-" + profile dir`, and the wrap put `"__"` first on its line — which is precisely the
trap this block's own header warns about, hit for the second time. Fixed by moving to
backticks. All 123 binds now land in the eight declared sections and nothing is orphaned.

The general point: **the cheatsheet's failure mode is silent and subtractive.** It does not
error, it renders — just with your binds filed under a section you never wrote. A parse
replica catches that; eyes on the panel mostly do not.

## Open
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
