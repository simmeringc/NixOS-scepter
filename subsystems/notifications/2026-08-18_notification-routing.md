# 2026-08-18_notification-routing.md: one funnel for every notification

_Snapshot: 2026-08-22. Status: **CONVERGED AND SHIPPED, partially verified.** Every
user-facing event on this desktop goes through the Noctalia notification area — the
freedesktop daemon — and nothing user-facing rides a toast except the desktop-switch name
pill. The funnel now has two lifetimes rather than one: expiring, and stays-until-dismissed
for patterns the repo names. What is still owed is listed under Open. Subject:
`desktop/niri/niri-screencapture.nix`, `desktop/niri/niri-desktops/` (plugin `Main.qml` +
`niri-desktops.nix`), `desktop/niri/niri-colorpicker/`,
`desktop/niri/noctalia-sticky-notifications.nix`._

## The rule

**All notifications go through the Noctalia notification window.** It is the one place a
message can be seen late, dismissed deliberately, and found again in history. Toasts
(Noctalia's `ToastService`, and the niri-desktops OSD pill) are fire-and-forget overlays
with none of that, so they are reserved for exactly one job: the desktop-switch name pill,
which is ambient and worthless two seconds later. Quit confirmations used to ride that
pill and were moved off it by explicit preference 2026-08-18: **no toasts for quitting
operations.**

## The popup's shape

The card runs Noctalia's compact density (`noctalia-notifications.nix` pins it beside
respectExpireTimeout): 320 logical px wide instead of 440, one row of 24px icon plus a
one-line summary, body elided at two lines. Compact has no X button and no action
buttons, which costs nothing here — right-click and swipe dismiss the card either way,
and every sender in this repo is `notify-send`/`gio::Notification` with no actions
attached. A future notification that wants a clickable action is the one thing that
would force this back to default density.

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

- **Quit confirmations** (Mod+Alt+Q desktop, Hyper+Q lane): the arm prompt's `-t` is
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

Dismissal is unchanged and matters more here than anywhere else, because a sticky card is
the one card that will not leave on its own: right-click, or swipe. Compact density has no
X button (see *The popup's shape*), and a sticky notification is the case that would force
that trade-off to be revisited.

## Thunderbird calendar alarms do not reach the funnel

They are the obvious first customer for the tier above and they cannot use it yet. State
that plainly, because the symptom looks like a broken notification rather than an absent
one. `CalAlarmMonitor.onAlarm()` handles a DISPLAY alarm by opening
`chrome://calendar/content/calendar-alarm-dialog.xhtml` and nothing else, gated only on
`calendar.alarms.show`. There is no pref that routes it to `org.freedesktop.Notifications`,
so no rule, filter or duration in Noctalia can see it. Turning `calendar.alarms.show` off
does not redirect the alarm, it deletes it.

A separate path does reach the daemon: `CalAlarmService` fires `onNotification` on a
schedule read from `calendar.notifications.times` (global pref, or a per-calendar
`notifications.times` override), and `CalAlarmMonitor.onNotification()` sends it through
`nsIAlertsService`, which on this machine lands in Noctalia like any other alert. It is
unset, so it fires for nothing. Setting it is what would make the Thunderbird entry in
`stickyNotifications.patterns` match anything. It also does not set `requireInteraction`,
which is exactly why the sticky tier is a receiver-side dial rather than a sender-side one.

The dialog itself is not the funnel's business, with one exception recorded here because it
reads as a rendering bug: Thunderbird persists that window's geometry in the profile
(`xulstore.json`, key `chrome://calendar/content/calendar-alarm-dialog.xhtml`), and a
persisted size overrides the `width="600" height="300"` the XHTML declares. Stuck at
1256x1384 it drew one alarm row at the top of a near-empty full-height window. Deleting the
key restores the declared size. Thunderbird rewrites the file on exit, so the edit only
sticks with Thunderbird closed.

## Every step announces itself (capture flows)

Silence must mean "the chord did not fire", nothing else. Each Hyper 1-6 flow notifies at
capture, and each editor flow notifies its outcome BOTH ways — "Saved <file>" or
"Discarded, nothing saved". The discard notice earns its place: closing satty without
Enter used to be silent and was repeatedly read as the hotkey being broken. Full per-bind
map in `niri-screencapture.nix`'s header.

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
  notification is missing. The desktops plugin now logs every quit arm and every
  no-active-desktop bail for exactly this diagnosis.
- **Sticky tier built, not yet seen fire.** The patch is in the running shell (the QML
  loads clean, `stickyPatterns` reads `["Thunderbird"]`) and no notification has matched
  it yet, because the only listed sender cannot reach the daemon. `notify-send -a
  Thunderbird test` is the one-command check.
- **`calendar.notifications.times` is the open decision**, and it is the whole reason the
  Thunderbird pattern currently matches nothing. Setting it makes calendar reminders
  arrive as real notifications and the sticky tier makes them wait. Not set here yet.
- Later additions to this system land here first: the rule ("notification area, never a
  toast, expiry = interaction window") is the contract new features inherit. The tier
  above widens the second clause rather than breaking it: expiry still equals the
  interaction window, and a sticky notification is one whose window does not close.
