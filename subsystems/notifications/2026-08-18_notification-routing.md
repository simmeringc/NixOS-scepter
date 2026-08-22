# 2026-08-18_notification-routing.md: one funnel for every notification

_Snapshot: 2026-08-18. Status: **CONVERGED AND SHIPPED, partially verified.** Every
user-facing event on this desktop goes through the Noctalia notification area — the
freedesktop daemon — and nothing user-facing rides a toast except the desktop-switch name
pill. The quit-prompt migration and the capture-flow announcements shipped today; what is
still owed is listed under Open. Subject: `desktop/niri/niri-screencapture.nix`,
`desktop/niri/niri-desktops/` (plugin `Main.qml` + `niri-desktops.nix`),
`desktop/niri/niri-colorpicker/`._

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
- Later additions to this system land here first: the rule ("notification area, never a
  toast, expiry = interaction window") is the contract new features inherit.
