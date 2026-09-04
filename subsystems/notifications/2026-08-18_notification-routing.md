# 2026-08-18_notification-routing.md: one funnel for every notification

_Snapshot: 2026-08-22. Status: **CONVERGED AND SHIPPED, partially verified.** Every
user-facing event on this workspace goes through the Noctalia notification area — the
freedesktop daemon — and nothing user-facing rides a toast except the workspace-switch name
pill. The funnel now has two lifetimes rather than one: expiring, and stays-until-dismissed
for patterns the repo names. Calendar reminders are the first customer of the second
lifetime and reach the funnel through `calendar.notifications.times`, not through
Thunderbird's alarms, which cannot leave their own dialog. What is still owed is listed
under Open. Subject: `desktop/niri/niri-screencapture.nix`, `desktop/niri/niri-desktops/`
(plugin `Main.qml` + `niri-desktops.nix`), `desktop/niri/niri-colorpicker/`,
`desktop/niri/noctalia-sticky-notifications.nix`,
`desktop/niri/noctalia-notifications.nix`, `desktop/niri/niri-send-to-workspace.nix`,
`comms/thunderbird.nix`._

## The rule

**All notifications go through the Noctalia notification window.** It is the one place a
message can be seen late, dismissed deliberately, and found again in history. Toasts
(Noctalia's `ToastService`, and the niri-desktops OSD pill) are fire-and-forget overlays
with none of that, so they are reserved for exactly one job: the workspace-switch name pill,
which is ambient and worthless two seconds later. Quit confirmations used to ride that
pill and were moved off it by explicit preference 2026-08-18: **no toasts for quitting
operations.**

## The popup's shape

The card runs Noctalia's **default** density (`noctalia-notifications.nix` pins it beside
respectExpireTimeout): the full 440 logical px card with icon, summary, body, X button and
action buttons.

It ran compact (320px, one row, body elided at two lines, no X button and no action
buttons) until the sticky tier landed, and compact was right for as long as it lasted:
right-click and swipe dismissed the card either way, and every sender in this repo is
`notify-send`/`gio::Notification` with no actions attached, so nothing lost a reachable
control. That note said a notification wanting a clickable control was the one thing that
would force the density back. A card that never leaves on its own is that case, and a
calendar reminder you are meant to read wants its body rather than a two-line elision.

## Where the card lands: every screen, and over fullscreen

`notifications.monitors` is `[]`, which Noctalia reads as every screen (`Notification.qml`
runs a Variants over the unfiltered screen list). Set 2026-08-23, replacing a pin to
`[ deviceManager.primary ]`, so a card fires on the desk display AND the TV. The cost taken
with it is the screens that are not really screens: the parked DP-1, where nothing sees it,
and the DP-2 streaming plug, where a card can draw over a Moonlight session. Toasts read the
same key.

**A fullscreen window does not stop a card, and that is a layer choice.**
`notifications.overlayLayer` is `true` (upstream's default, and what is live in
`settings.json`), and `Notification.qml`, `ToastScreen.qml` and `OSD.qml` all map it to
`WlrLayer.Overlay` rather than `WlrLayer.Top`. niri's wiki is explicit about what the two
mean: a focused fullscreen window "will render above the top layer", and "only the overlay
layer will show up on top of full-screen windows". So notifications, toasts and the OSD draw
over a fullscreen game or video exactly as they do on the desktop, and a sticky card sits
there until dismissed by hand.

**Nothing on the fullscreen side takes them away.** `fullscreen-focus` (the window-management
subsystem's seal) has three jobs — swap niri's bind set, mute unfocused audio, pause
`voxtype-ptt-watcher.service` (no unit is swapped) — and notifications are in none of them.
There is no do-not-disturb keyed off the sealed state and no `layer-rule` in `config.kdl`.
Suppressing cards in fullscreen would be a new dial, not a setting that exists.

Sound does not follow the card: `notifications.sounds.enabled` is false. Were it ever turned
on, the seal's mute would not reach it either — the stream belongs to noctalia-shell and is
attributed to no window, and an unattributed stream is deliberately never muted.

## The daemon, verified

- `org.freedesktop.Notifications` is owned by noctalia-shell (checked with `busctl
  GetNameOwner` 2026-08-18).
- `org.gtk.Notifications` has NO owner, which matters: GLib's `GNotification`
  (`gio::Notification`) tries the GTK backend first and falls back to freedesktop, so
  GTK apps land in the same funnel with no configuration. The color picker depends on
  this (below).

## Delivery paths (all three end in the same window)

| Path | Who uses it | The catch that was hit |
|---|---|---|
| `notify-send` in a script | every capture script in `niri-screencapture.nix` | each script carries `pkgs.libnotify` in `runtimeInputs`, so scripts are self-contained |
| `notify-send` spawned from a Quickshell plugin | niri-desktops quit prompts (`quitNotify` in `Main.qml`) | plugins spawn by bare name from the session PATH, and **nothing put libnotify there** — script runtimeInputs are invisible outside the script. `niri-desktops.nix` adds `pkgs.libnotify` to `home.packages` for exactly this; without it the spawn fails silently and quit prompts show nothing |
| `gio::Notification` over D-Bus | Eyedropper's pick notification ("Color picked, #hex copied"), built into the loupe patch | none — no binary needed, works for the resident instance |

## Timed prompts: expiry IS the interaction window

A notification that invites an action carries an expire timeout equal to exactly how long
that action can land, one source of truth for both:

- **Quit confirmations** (Mod+Alt+Q workspace, Hyper+Q lane): the arm prompt's `-t` is
  `confirmCloseTimer.interval` (2500 ms) read from the same Timer that gates the second
  press, so the prompt cannot outlive or undercut the window. Sent with `notify-send -p`
  / `-r`, so re-arms and the arm→"Close canceled" sequence update ONE notification
  instead of stacking.
- **Window-capture pick** (Hyper+4): the "Click a window (10s)" prompt runs `-t 10000`
  against `timeout 10` on the picker itself, so the pick state dies with the countdown
  (see the window-capture subsystem for the mechanism).

Outcome notices that invite nothing ("Close canceled ... kept N windows", "Saved
shot-*.png") use flat short timeouts.

## The other lifetime: notifications that wait for a hand

Everything above expires. So does urgency 2: Noctalia gives critical
`criticalUrgencyDuration` (15 s here) rather than the freedesktop "must persist", so a
message worth acting on and one worth ignoring both leave the screen on a timer.

The one escape upstream ships belongs to the SENDER. `calculateDuration()` returns -1 for
`expireTimeout == 0`, and `updateAllProgress()` skips every card whose duration is -1, so
`notify-send -t 0` stays until dismissed and nothing else does. That leaves the decision
with each program, which is the wrong owner: the programs that most need to interrupt are
the ones least likely to have asked.

`noctalia-sticky-notifications.nix` moves the decision to the repo. It patches
`calculateDuration()` with a pattern list from
`my.desktop.niri.stickyNotifications.patterns`, tested against "appName summary body", and
returns -1 on match. **The test runs ahead of the expire-timeout branch**, so a listed
pattern beats the sender's own `-t` rather than losing to it. Pattern syntax is Noctalia's
own (`/regex/`, `*glob*`, plain case-insensitive substring), so a pattern worked out in the
rules editor means the same thing here; the module header records why the glob branch is
reimplemented rather than copied.

**A second patch in the same module is what makes "until dismissed" true**, and the tier is
a lie under load without it. Popups are capped at `maxPopups` (5), a new card inserts at
index 0, and the overflow loop drops index `count-1`. A sticky card never expires, so it is
always the oldest card present, so it was always the one evicted: five later notifications
silently deleted the one notification that was meant to wait, which is precisely the
away-from-desk case the tier exists for. The patched loop walks past sticky cards and evicts
the oldest EXPIRING one instead. When every card is sticky it evicts nothing and the list
grows past `maxPopups`. That is the deliberate direction to be wrong in: a pile of cards you
must clear is recoverable, a reminder deleted before you saw it is not.

Dismissal therefore matters more here than anywhere else, and it is why *The popup's shape*
now pins the default 440px density instead of compact. A card that never leaves on its own
is the one card whose X button has to be visible rather than a swipe gesture you have to
know about. Compact's own note called this case as the thing that would force the density
back, and it did.

## Thunderbird calendar alarms do not reach the funnel

They are the obvious first customer for the tier above and they cannot use it yet. State
that plainly, because the symptom looks like a broken notification rather than an absent
one. `CalAlarmMonitor.onAlarm()` handles a DISPLAY alarm by opening
`chrome://calendar/content/calendar-alarm-dialog.xhtml` and nothing else, gated only on
`calendar.alarms.show`. There is no pref that routes it to `org.freedesktop.Notifications`,
so no rule, filter or duration in Noctalia can see it. Turning `calendar.alarms.show` off
does not redirect the alarm, it deletes it.

A separate path does reach the daemon, and it is the one this machine uses.
`CalAlarmService` fires `onNotification` on a schedule read from
`calendar.notifications.times` (global pref, or a per-calendar `notifications.times`
override), and `CalAlarmMonitor.onNotification()` sends it through `nsIAlertsService`, which
on Linux is the freedesktop daemon. `comms/thunderbird.nix` sets it to `-PT15M`, so every
event in every subscribed calendar notifies fifteen minutes before it starts, the
`"Thunderbird"` entry in `stickyNotifications.patterns` matches, and the card waits.

Two consequences of taking this path, both deliberate. It fires for EVERY event in EVERY
subscribed calendar rather than only ones carrying an alarm, so the coverage is blanket
instead of per-event and does not vary by provider: the Fastmail, Google and iCloud
calendars are all just CalDAV here and all inherit the one global. And it does not set
`requireInteraction`, which is exactly why the sticky tier is a receiver-side dial rather
than a sender-side one.

**Silencing ONE calendar is a trap, and an empty override is the trap.** The lookup is
`item.calendar.getProperty("notifications.times") || this.gNotificationsTimes`, so a
per-calendar value of `""` is falsy and falls straight through to the global. Clearing the
Notifications field in a calendar's Properties dialog stores exactly that `""`, which means
the UI has no way to express "off": clearing the field asks for the global, not for silence.
A value that is non-empty but parses to no timeouts is what actually silences a calendar,
because `calculateNotificationTimeouts` trims each comma-separated entry and skips the empty
ones. A single space does it. Live example on this profile: `Internal Events` carries `""`
and notifies on the global schedule regardless.

The dialog itself is not the funnel's business, with one exception recorded here because it
reads as a rendering bug and is not one. It drew one alarm row at the top of a near-empty
full-height window, 1256x1384, and Thunderbird had that size persisted in the profile
(`xulstore.json`, keyed by the dialog's chrome URL). **The persisted size was the symptom,
not the cause, and deleting it fixes nothing.** 1256x1384 is niri's ordinary tiled window
size on DP-3: 21 of the 22 windows open while this was diagnosed were exactly that, a
Thunderbird window among them. The dialog opens TILED, so its `width="600" height="300"`
never applies (a tiled Wayland window does not choose its size), niri hands it the column,
and Thunderbird dutifully records what it was given. Delete the key and the next alarm
records it again.

The fix is a niri `window-rule` matching `app-id="^thunderbird$"` and
`title="^Calendar Reminders$"` with `open-floating true` (`config.kdl`, beside the PiP and
Steam-toast rules). Floating hands the size choice back to the declared 600x300. The title
match is the localized `calendar-alarm-dialog-title` string, so changing Thunderbird's UI
language is what breaks the rule, and the symptom is the full-column window returning.

**The general lesson, which is not about Thunderbird:** on a tiling compositor, an app's
remembered window geometry is a record of what the compositor last gave it. Reading it as
the app's own preference inverts cause and effect, and every "fix" aimed at the app is
inert.

## Every step announces itself (capture flows)

Silence must mean "the chord did not fire", nothing else. Each Hyper 1-6 flow notifies at
capture, and each editor flow notifies its outcome BOTH ways — "Saved <file>" or
"Discarded, nothing saved". The discard notice earns its place: closing satty without
Enter used to be silent and was repeatedly read as the hotkey being broken. Full per-bind
map in `niri-screencapture.nix`'s header.

**Window sends joined the same rule 2026-08-22.** Sending a window to a numbered
lane (Mod+Shift+1-9 and Mod+Shift+0 for the tenth) or to another workspace
(Mod+Alt+Shift+1-9, Mod+Alt+Shift+0) leaves the focus behind by design, which makes the
window's disappearance the only feedback the chord gives — the capture flows' failure
mode exactly. Mod+Shift+Page_Up/Down are the deliberate exception and stay silent: those
travel with the column, so arriving is the confirmation. Both send paths
answer with "Sent to Lane 3 (Docs)" / "Sent to Workspace 2 (Media)" over the window's
own title, under the app name `Windows`: the lane binds from
`niri-send-to-workspace.nix`, the workspace binds from `sendNotify` in the workspaces
plugin's `Main.qml`. Neither carries a replace id — two sends are two destinations, and
stacking them is honest.

## Acting on one: `Mod+Alt+Tab` goes to the sender

Everything above is about a notification being SEEN. The chord is about it being answered:
it takes you to the window that sent the most recent one, across lanes, workspaces and
displays, and the same chord presses again to put you back where you were. It inherits
this document's contract
rather than widening it — it sends nothing, changes no lifetime, and its own two notices
("nothing has notified you this session", "nothing that notified you has a window open")
are ordinary short-timeout cards in the funnel.

The one thing worth knowing here rather than there: it does NOT read the funnel. Which
window sent a notification is knowable only from the D-Bus sender, and Quickshell's
`Notification` type exposes `hints` but never the sender, so the shell cannot see it at
any price — the chord is fed by a separate bus monitor. That is also why it can tell two
Ghostty windows apart when the notification names only the app.
`2026-08-25_notification-jump.md` has the mechanism, the wire evidence, and the ladder.

## Open

- ~~Expiry honoring~~ **RESOLVED 2026-08-18, and the doubt was right**: Noctalia's
  default is `respectExpireTimeout: false`, which showed every timed prompt for its
  per-urgency duration (8 s normal) instead of its window.
  `noctalia-notifications.nix` pins it true on every login. Untimed notifications keep
  the per-urgency defaults.
- ~~Quit prompts unverified~~ **VERIFIED 2026-08-18** end to end (arm log + history
  entry + popup) after a shell restart. One restart mattered beyond QML reload: a shell
  instance that predated the plugin edit sat silent even on the arm path, so "did
  noctalia-shell restart since the edit" is the first question when a plugin
  notification is missing. The workspaces plugin now logs every quit arm and every
  no-active-desktop bail for exactly this diagnosis.
- **Sticky tier built and wired, not yet seen fire.** Both patches are in the running
  shell (the QML loads clean, `stickyPatterns` reads `["Thunderbird"]`, the overflow loop
  carries `overflowIdx`), the density is `default`, and `calendar.notifications.times` is
  `-PT15M`. What has not happened is a real reminder arriving and waiting.
  `notify-send -a Thunderbird test` is the one-command check for the tier; the calendar
  path additionally needs a Thunderbird restart to read the pref, and then an event
  within fifteen minutes.
- **Fullscreen pass-through is read from config, not seen fire.** The layer values and the
  niri wiki agree, but no card has been watched landing on a fullscreen window here. The
  check is one `notify-send` while a fullscreen window holds focus.
- **The floating alarm-dialog rule is unverified**, for the same reason: it needs an alarm
  to fire. If the window still takes a column, the title match is the thing to check first
  (`niri msg --json windows`), because that string is localized.
- Later additions to this system land here first: the rule ("notification area, never a
  toast, expiry = interaction window") is the contract new features inherit. The tier
  above widens the second clause rather than breaking it: expiry still equals the
  interaction window, and a sticky notification is one whose window does not close.
