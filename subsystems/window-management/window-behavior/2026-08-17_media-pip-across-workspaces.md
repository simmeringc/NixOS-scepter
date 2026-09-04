# Media PiP across lanes: a floating window that follows you

_Snapshot: 2026-08-17. Status: **LIVE and confirmed working 2026-08-23.** The switch has run,
`sticky-windows.service` is active, and in daily use the player floats, follows you across
lanes, does not tile, resizes by dragging its edge, and pauses from the keyboard. The want,
in one line: the macOS picture-in-picture behaviour, where a YouTube video floats above the
workspace and is on every Space rather than on the one you opened it from. Subject:
`modules/features/desktop/niri/config.kdl` (the window rule) and
`modules/features/desktop/niri/sticky-windows/` (the daemon); the third subject,
`modules/features/browsers/firefox.nix` (the PiP prefs), no longer exists. Everything below
marked "verified" was read out of niri 26.04's own source or this machine's running session
on 2026-08-17, and the 2026-08-23 amendments say where that turned out to be wrong._

_Amended 2026-08-23: **D2 below is overtaken.** Firefox was removed and Chrome is the only
browser (`subsystems/browsers/2026-08-23_chrome-only.md`), so "use Firefox" is no longer a
choice this machine can express. The mechanism is unaffected — the daemon and the window
rule never cared which browser opened the player — but the config now carries only the
Chrome match, which was always the title-only one. The PiP-prefs half of the subject is
gone with `firefox.nix`, and the Firefox measurements below stand as measurements. The one
real loss is that Firefox's PiP was a **native Wayland** window while Chrome's comes through
Xwayland with its own size hints, so the resize ladder is a request rather than a guarantee
now; see the sizing section. **The Xwayland half of that sentence is wrong** — corrected
2026-08-23, Chrome 151 is native Wayland here too; see the resize section below. The ladder
is still only a request, for the ordinary reason that a client may hold a minimum size._

_Amended again 2026-08-23. **The window rule is byte-identical to what it was before that
day's work**, after a round trip that added a border, deleted the rule entirely, and put it
back. The player floats, follows lanes, does not tile, and resizes by dragging its edge —
the same four things it did that morning. Net additions for the day: one play/pause key
(`XF86AudioPlay`), because nothing could pause the player at all. Net deletions: the
`Hyper+P` size key, removed on request. **One standing rule came out of it: this window never
gets a border**, which is what broke click-and-drag in the first place. Two factual claims
in this document were also wrong and are corrected below — Chrome is a native Wayland client
here, not an Xwayland one, and `prefer-no-csd` does not govern this window. See "The border
broke click-and-drag resize". All of it is `config.kdl`, an out-of-store symlink, so niri
hot-reloads it; nothing needs a rebuild._

## The browser question, settled: Firefox, and Chrome adds nothing

> **Overtaken 2026-08-23.** Firefox is gone; this section is the reasoning as it stood, and
> the measurement table in it is still the reference for both players. Note the irony worth
> keeping: Chrome was dismissed here as "the browser that is here for WebHID and nothing
> else", and WebHID is precisely why it is the one that survived.

Firefox's PiP is a real window, not a canvas trick, and it is already matchable here:

- Firefox 153.0.3 runs **native Wayland** on this machine (`MOZ_ENABLE_WAYLAND=1` in the
  running process env), so the PiP player is an ordinary `xdg_toplevel` that niri sees and
  can rule on. No Xwayland, no xwayland-satellite indirection.
- Its app-id is `firefox` and its title is exactly **`Picture-in-Picture`**. That title is
  static, not the video's: `browser/omni.ja` ships
  `pictureinpicture-player-title = Picture-in-Picture` and `player.xhtml` carries
  `<title data-l10n-id="pictureinpicture-player-title">`, with nothing overwriting
  `document.title` afterwards. A title match is therefore stable across videos, sites and
  restarts, which is what makes a window rule viable.

Chrome would give one thing Firefox does not: the Document PiP API, i.e. a PiP window that
can hold arbitrary page content rather than a bare video. Nothing in this want needs it, and
paying for it means running the video in the browser that is here for WebHID and nothing
else (`browsers/chrome.nix`). **Use Firefox** — but Chrome's player is supported too, and
measuring it on 2026-08-17 turned up the one thing that would have broken a copy-paste rule:

| | Firefox 153 | Chrome 151 |
| --- | --- | --- |
| app-id | `firefox` | **empty string** |
| title | `Picture-in-Picture` | `Picture in picture` |

Chrome's player carries no app-id at all, so **only the title can match it**. The titles are
also not the same string in either punctuation or case, so neither rule covers the other and
both are needed.

> **The explanation given here was wrong, corrected 2026-08-23.** It said the player arrives
> through Xwayland and the empty app-id is an X11 window with no WM_CLASS, reasoning from
> "nothing in this config sets an ozone flag". Chrome 151 needs no flag: it is a native
> Wayland client by default and sets no app-id on the player toplevel. Measured with a player
> open — `xwininfo -root -tree` lists Steam's windows and not one Chrome window. The match is
> unaffected. The story was not: it went on to produce two wrong diagnoses of the player's
> resize behaviour, both in "The border broke click-and-drag resize" below.

What macOS actually gives that neither browser can: the window is on every Space. That is a
compositor property, not a browser one, and it is the entire gap.

## niri 26.04 has no sticky window, and the open PR is not worth carrying

Verified against the running compositor and the v26.04 source:

- No action. `niri msg action --help` has `toggle-window-floating`,
  `move-window-to-floating`, `focus-floating` — nothing sticky, nothing pinned.
- No window rule, and no IPC field. `niri msg -j windows` reports `is_floating` and no
  `is_sticky`. (`is_sticky_obscured_under` in `src/niri.rs` is unrelated: it is the hit-test
  for layer-shell surfaces sitting above the layout.)

Upstream state, read 2026-08-17:

- **Issue #932** "Pinned/sticky/show on all lanes floating windows", open, 515
  reactions. YaLTeR is actively designing it — his use-case collection post is 2026-06-25
  and he was still working through mouse-transparency semantics on 2026-07-07. PiP is his
  own use case number two, worded almost exactly as this document's ask.
- **PR #3302** "Add `open-sticky` window rule for sticky floating windows across
  lanes", open since 2026-01-23, +1460/−145 across 28 files. Last touched 2026-04-17,
  `mergeable_state: dirty` (conflicts with main), zero review comments, and the author's own
  description says it was written with Codex assistance.

So the feature is coming and its shape is not settled. **Do not carry #3302 as a patch.**
This repo already carries three niri patches (`hide-spare-lane/`, `niri-desktops/`'s overview
ring, `srgb-clamp/`; _amended 2026-09-04: eight now, niri-desktops x2, hide-spare-lane,
srgb-clamp, niri-edge-park, niri-ipc-geometry, niri-monitor-slot-in and
niri-mru-focus-command_), and each is small and surgical; a conflicted 28-file feature branch
rebased on every nixpkgs bump is a different class of debt, for a feature whose upstream
design may land differently anyway.

## What niri does give us to build on

All verified in v26.04 source:

1. **Floating renders above tiling.** `Workspace::tiles_with_render_positions` returns
   `floating.chain(scrolling)`. A floating PiP is above the work on its own lane for
   free.
2. **But floating hides under a focused fullscreen window.**
   `Workspace::is_floating_visible` — *"If the focus is on a fullscreen scrolling window,
   hide the floating windows"* — unless the floating space is itself active or raised. Only
   the layer-shell **overlay** layer survives a fullscreen window (`is_sticky_obscured_under`
   tests `Layer::Overlay` before it ever consults `render_above_top_layer()`). This bounds
   what any floating-window design can promise, and it is why option O3 exists below.
3. **The event to key off:** `WorkspaceActivated { id, focused }`, where `focused: true`
   documents itself as *"this is now the single focused lane"*. Activations on a
   non-focused output — which is what parking lanes on Virtual-1 produces — carry
   `focused: false` and are exactly what we must ignore.
4. **The move that works across outputs.** `MoveWindowToWorkspace { window_id, reference,
   focus }` with `reference = {"Id": <lane id>}`.
   `Niri::find_output_and_workspace_index` resolves an `Id` to *that lane's own output*
   and index, and the by-id handler then calls `move_to_output(Some(window), output,
   Some(index))` when the target output is not the active one. One call therefore does both
   jobs: hop to the next lane, and pull the window back off Virtual-1 after a workspace switch.
5. **The move keeps the window floating.** `Monitor::move_to_workspace` passes
   `removed.is_floating` straight into `add_tile`.

**The trap, and it decides the implementation language:** `niri msg` cannot express point 4.
`impl FromStr for WorkspaceReferenceArg` parses any numeric argument as `Index`, never `Id`,
and an `Index` resolves against the *window's own* output — the ambiguity already recorded in
`niri-focus-app.nix` (measured 2026-08-16, DP-3 and Virtual-1 carry duplicate indices, so an
index move off Virtual-1 lands on Virtual-1's own lane of that index). Named lanes would
dodge it, but this session names lanes `desk:1·5` at runtime and unnamed spare lanes have no
name at all. **The daemon must speak the socket directly** (`$NIRI_SOCKET`, one JSON line,
`{"Action":{"MoveWindowToWorkspace":{...}}}`) rather than shelling out to `niri msg`, which is
the one way this differs from `fullscreen-focus.py`.

## M0, measured 2026-08-17

Every number here comes from this machine, with a real Firefox PiP player, before any Nix
was written. Two of the plan's own worries were wrong and are struck out below.

- **The move is imperceptible, not a pop.** 0.2–0.9 ms from the `WorkspaceActivated` event
  arriving to niri acknowledging the move, across a dozen switches. R1 as written assumed a
  visible late arrival; at this latency the window is in place within the same frame the
  switch animates.
- **Floating position survives a round trip through the parking output, exactly.** Pushed
  to a Virtual-1 lane the player was clamped to that output's smaller logical size
  (379,73 → 101,44.5); pulled back to DP-3 it returned to 379,73 to the pixel. niri keeps
  floating positions per output, so R3 does not happen.
- **One call really does cross outputs.** `MoveWindowToWorkspace` with `{"Id": …}` moved the
  player DP-3 → Virtual-1 → DP-3 with no `move-window-to-monitor` step, confirming the
  by-id handler's `move_to_output` path and the whole reason the daemon speaks the socket.
- **Without a rule the player is not a PiP at all.** Opened bare, it joined the scrolling
  layout and was handed a 936×1018 tile for a 480×270 video. With `open-floating` it opens
  at Firefox's own remembered geometry, which settles the "no size rule" decision as
  correct rather than merely intended.
- **`open-focused false` did not stop it taking focus** when the player was opened by hand
  with Ctrl+Shift+], which Firefox presumably follows with an activation request. Left in
  the rule: the path that matters is the pref-driven one (the player opening by itself on a
  tab switch), and that could not be tested until the pref is activated. Re-check then.
- **The event stream's opening burst is a free startup sync.** `WorkspacesChanged` carries
  `is_focused`, so a daemon started or restarted mid-session collects the player onto the
  lane you are standing on without a switch. Verified twice.
- **`WindowOpenedOrChanged` can carry `workspace_id: null`** while a window is mid-move.
  Recording that as a location makes the next comparison decide the window is already home.
  The shipped daemon ignores nulls; the spike did not, and that is the one bug M0 found.

## Options

- **O1 — sticky-windows daemon.** Firefox's own PiP window, opened floating by a niri window
  rule, plus a small user service that moves it to each newly focused lane over the IPC
  socket. Roughly 150 lines of Python in the shape `fullscreen-focus/` already established.
- **O2 — wait for upstream `open-sticky`.** Zero code, unknown date, and nothing to watch in
  the meantime.
- **O3 — layer-shell overlay player.** `mpvpaper -l overlay` (nixpkgs has 1.8) or a Quickshell
  overlay surface, fed a yt-dlp URL. This is the only design that is genuinely always visible,
  including over a fullscreen game, because layer surfaces are per-output and not per-lane
  (point 2 above). It also stops being the browser: no account, no queue, no captions UI, no
  SponsorBlock, and it needs its own control surface (mpv IPC socket plus binds) because a
  wallpaper-shaped client takes no input.
- **O4 — scratch lane plus a peek bind.** No code. Not the ask: it is checking in on a video,
  not watching one while you work. YaLTeR's own framing in #932 draws the same line.

## Decisions

- **D1 — build O1 now, and delete it when upstream lands.** It keeps the browser as the
  player, needs no patch, and the whole module becomes one `open-sticky true` line in
  `config.kdl` the day niri ships it. Write that expectation into the module header so the
  removal is obvious later.
- **D2 — ~~Firefox, not Chrome~~ (above). REVERSED BY REMOVAL 2026-08-23**, not by
  re-argument: Firefox is uninstalled, so Chrome is the player by default rather than by
  decision. Nothing in D1 or D4 depends on which browser it is.
- **D4 — keep niri's lane slide, decided 2026-08-17.** The player is on the
  destination lane 0.2–0.9 ms after the activation event, which is before niri renders the
  first frame of the switch, so it never arrives late. What is visible is the lane
  itself sliding in and carrying the player with it, because a window that belongs to a
  lane cannot sit still while that lane moves. The only ways to stop it are to
  drop the lane-switch animation desktop-wide, or to stop using a window at all (O3).
  Both were offered and declined: the slide is wanted. **This closes the transition as a
  question, not as an open item.**
- **D3 — no O3 in v1.** Revisit only if "over a fullscreen game" turns out to be the real
  want; it is a different subsystem's worth of work (a player, not a window rule).

## The design

### The window rule

> **Deleted and restored on 2026-08-23; the live rule is byte-identical to what it was
> before that day's work.** Only the Firefox match node is gone (it left with the browser).
> The deletion was an attempt to fix a resize regression that the rule had not caused, and it
> cost the follow behaviour as well. See "Dragging the player's edge" below. The one standing
> instruction it left behind: **this window never gets a border.**

```kdl
// Firefox's PiP player. Title is the match, not the app-id: every Firefox window shares
// app-id "firefox", and the PiP player's title is a fixed string from player.xhtml
// (pictureinpicture-player-title), never the video's name. Floating so it sits above the
// lane's work; sticky-windows/ is what keeps it on the lane you are looking at.
window-rule {
    match app-id="^firefox$" title="^Picture-in-Picture$"
    open-floating true
    open-focused false
    default-floating-position x=32 y=32 relative-to="bottom-right"
}
```

No size rule on purpose: Firefox remembers its own PiP geometry per user and restores it,
and a `default-window-height` here would fight that every time. Add one only if the restored
size proves wrong.

`open-focused false` matters more than it looks: without it, PiP-on-tab-switch (below) steals
focus mid-typing.

### Size

`Hyper+P` steps the player up a 16:9 ladder — 480×270, 640×360, 854×480, 1280×720 — and
wraps from the largest back to the smallest, so one key covers both directions and nothing
can get stuck at an end. It resizes the player *wherever it is and without focusing it*,
which an ordinary resize bind cannot do, because the player is deliberately never the
focused window.

The next rung is chosen from the window's current width rather than from a counter. That
keeps the ladder working after you have dragged the player to some size of your own, and it
means no state has to survive a restart.

Verified 2026-08-17 on Chrome's player, which is the harder case: an X11 client with its own
size hints took every rung, both directions, plus an explicit `720x405`. Firefox's player is
a Wayland window and takes what the compositor gives it, so it is the easier one.

**Free-form resizing is `Super` + right-drag, and the ladder does not replace it.** Dragging
a corner with a bare pointer does nothing here and never will: a niri floating window has no
draggable border to grab, so the compositor's resize gesture is the mod key plus the right
button, and niri picks the edge from where the pointer already is (`resize_edges_under`), so
holding it near a corner resizes from that corner exactly like dragging one. `Super` is the
mod key because nothing in `config.kdl` sets `mod-key`, and no bind shadows the right button
(`Mod+MouseMiddle` for the overview is the only mouse bind here).

Firefox's player also draws its own corner handles, and niri implements the client-initiated
resize request they use (`resize_request`, `src/handlers/xdg_shell.rs`), so those should work
too — untested, because Firefox restarted mid-session before it could be tried. Chrome's
player draws no handles, so there it is the gesture or the ladder.

### The Firefox side

_Void 2026-08-23 — `browsers/firefox.nix` is deleted. Kept because the mechanism note is the
reusable part: a policy engine with a prefix allowlist is how you set a browser pref without
taking ownership of the whole profile directory, and the same question ("is there a managed
lever, or is this profile-only UI state?") is the first one to ask of Chrome._

`browsers/firefox.nix` was policy-only (no declared HM profile), and could stay that
way: Firefox 153's `Policies` module allows the `Preferences` policy for any pref under a
fixed prefix list, and `"media."` was in that list (`allowedPrefixes` in `browser/omni.ja`).
So the prefs went in as `policies.Preferences` with no profile declaration and no `user.js`.

The one that produces the macOS feel:

- `media.videocontrols.picture-in-picture.enable-when-switching-tabs.enabled = true` — the
  video pops itself into PiP when you switch away from its tab, rather than waiting for you
  to click the toggle. This is the behaviour, not the window rule; without it you are still
  reaching for a button.

Worth setting at the same time, each a one-liner: `keyboard-controls.enabled` (space/arrows
in the PiP window), `display-text-tracks.enabled` (captions survive the move), and a decision
on `auto-close.enabled` (whether the PiP closes when the video ends).

### The daemon: `modules/features/desktop/niri/sticky-windows/`

Same two-file shape and packaging as `fullscreen-focus/`: `sticky-windows.nix` +
`sticky-windows.py`, `pkgs.writers.writePython3Bin` so flake8 runs at build time,
`writeShellApplication` to pin `niri` on PATH, nixos-class options read by a homeManager-class
user service, gated on `my.desktop.environment == "niri"` and `NIRI_SOCKET`.

Mechanism, which is deliberately stateless — the session's own state is the state:

1. Open `$NIRI_SOCKET`, request the event stream, and keep a second short-lived connection
   for actions.
2. Maintain the sticky set from `WindowsChanged` / `WindowOpenedOrChanged` / `WindowClosed`:
   every window whose app-id and title match the configured regexes. A set, not a single id,
   because Firefox happily opens several PiP windows at once.
3. On `WorkspaceActivated { id, focused: true }`, for each sticky window whose `workspace_id`
   is not already `id`, send
   `{"Action":{"MoveWindowToWorkspace":{"window_id":<w>,"reference":{"Id":<id>},"focus":false}}}`.
   `focus: false` is what keeps the keyboard where you left it.
4. Ignore `focused: false` entirely, and additionally skip any target lane on the parking
   output. Two independent guards against yanking the PiP onto the invisible Virtual-1.
5. On open, move a newly matched window to the currently focused lane, so the first
   PiP of a session behaves like every later one.

Options to expose: `enable`, `matches` (app-id + title pairs, defaulting to both players),
`sizes` (the resize ladder), `followTiled`, and `parkOutputs` (defaulting to `Virtual-1`,
mirroring `niri-desktops`). _Amended 2026-09-04: the default is
`[ my.desktop.niri.parkingOutput ]`, DP-1, since the parking output moved off Virtual-1;
the window rule itself is unchanged and matches `config.kdl`._

**The escape hatch is the floating state itself.** Only floating windows are followed, so
`Mod+Shift+Space` tiles the player and parks it on the lane it is on; floating it again
resumes the following. That deliberately avoids a stickiness flag of our own, which would
need somewhere to live, an IPC to toggle, and a way to stay in sync with a session that can
close the window underneath it. `followTiled = true` gives up the hatch and follows a
matched window whatever layout it is in.

## Driving the player you never focus

_Added 2026-08-23, after a day on the Chrome player. Live in `config.kdl`._

The design decided early that the player is never the focused window: the rule opens it
`open-focused false` and the daemon moves it `focus: false`, so the keyboard stays in
whatever you are actually doing. That is right, and it is also the source of all three
complaints below. Every ordinary way of driving a window goes through focus, so each thing
you want to do to the player needs its own focus-free path.

**Size keys: gone, both of them.** A shrink key (`Mod+Ctrl+Alt+P`, the direction
`sticky-windows-resize` always accepted but never had a bind) was added and then removed
within the hour, taking the older `Hyper+P` grow key with it. Removed on request, and the
request was right: a size ladder on the keyboard is a workaround for not being able to drag
the player, and the drag was broken by something else entirely (below). Dragging works again
and the keys stay gone. `sticky-windows-resize next|prev` is still installed and still works
from a shell.

**Play/pause, `XF86AudioPlay` → `noctalia-shell ipc call media playPause`.** Chrome's PiP
pauses two ways, and this session had shut off both: the hover controls need the pointer on
the window, and Space needs the window focused. So there was no way to pause the video from
where you were sitting. The keyboard has the key — the NuPhy Air75 V3's Consumer Control
node reports `KEY_PLAYPAUSE` — and nothing was bound to it, so it fell through to the
focused window, and Chrome does not take media keys on Wayland. Nothing caught it anywhere.

Noctalia's `media` target rather than adding `playerctl`: the shell is already the MPRIS
client here (`desktop/niri/noctalia-media-sessions/`), and `MediaService.findActivePlayer()`
prioritises whatever is actually playing, so the key needs no player picked in advance. Note
the verb: `media toggle` opens the panel, `media playPause` is the action. Chrome does
publish MPRIS for this — measured, `org.mpris.MediaPlayer2.chromium.instance*` with
`CanPause true`.

### The border broke click-and-drag resize, and three fixes chased the wrong cause

_Whole episode, 2026-08-23, ending where it started. The player's rule is back to exactly
what it was before any of it. Kept in full because the failure was diagnostic, not technical:
the fix was tried three times before the actual change was checked._

**What was true at the start of the day.** Firefox had been removed, the window rule from
2026-08-17 was in place, and Chrome's player floated, followed lanes, did not tile, and
**resized by dragging its edge**. That last one is the baseline every wrong answer below
denied.

**The change that broke it: a 4px border on the window rule.** Added to make the edge
visible, on the reported complaint that you could not tell when the pointer was on it.
Click-and-drag stopped working from that moment. The likely mechanism, and it is inference
rather than measurement: Chrome draws its own frame with an invisible resize margin in a ring
around the video, niri paints its border into that same ring, and the pointer then lands on
compositor paint instead of on Chrome's handle. **The edge being hard to see is the price of
the edge being grabbable.** No border on this window, ever.

**Wrong answer 1: "the edge is just hard to see."** That was the border itself — a fix that
was also the regression.

**Wrong answer 2: "the drag is Chrome's gesture, so the cursor is Chrome's to set, and we
cannot help."** Built on this file's own claim that Chrome arrives through Xwayland, which
made `_NET_WM_MOVERESIZE` the obvious mechanism. **Chrome is not on Xwayland.** Measured with
a player open: `xwininfo -root -tree` on the xwayland-satellite display lists Steam's windows
and not one Chrome window. Chrome 151 is a native Wayland client and simply sets no app-id on
the player toplevel. `config.kdl` and `sticky-windows.py` both carried the Xwayland story and
both are corrected. The claim was wrong; the conclusion drawn from it was wrong too.

**Wrong answer 3: "`prefer-no-csd` is global, so no window here can be edge-dragged; use
`Mod`+right-drag or drop the flag desktop-wide."** The reasoning: the flag asks clients to
skip their own decorations, Chrome's binary contains `zxdg_decoration_manager_v1`, therefore
Chrome takes server-side decorations and draws no handles. **The binary containing the
protocol string does not mean Chrome requests SSD for this window, and the working baseline
proves it does not.** `prefer-no-csd` was a red herring and is untouched.

**Wrong answer 4, the most expensive: deleting the rule.** Following "let Chrome work
naturally", the whole rule went — no `open-floating`, no `open-focused false`, no position.
That does not restore the drag, because the border was already gone by then, and it costs
both other behaviours: without `open-floating` the player takes a full tile (936x1018 for a
480x270 video), niri's own auto-float does not catch it (`window/mod.rs`
`compute_open_floating` wants a parent toplevel or a fixed height, and the player is
neither), and the daemon follows floating windows only, so it stops following too. Reverted.

**The measurements that survive**, all worth keeping even though the diagnosis they served
was wrong:

| Measurement | Result |
|---|---|
| Chrome's transport | native Wayland; zero Chrome windows on the Xwayland display |
| `firefox-153.0.3` and `zxdg_decoration_manager_v1` | **zero** occurrences — Firefox could never take SSD |
| niri's pointer-resize entry points | `Mod`+right-drag (`input/mod.rs`, outer *third* of the window) and client-initiated (`handlers/xdg_shell.rs` `resize_request`) |
| niri hover cursor | none, for any window; the cursor is named only once a grab begins |
| player without `open-floating` | full tile, does not follow |

`Mod`+right-drag remains available as a second way to resize, from whichever outer third the
press lands in. It focuses the window on the way (`activate_window` runs before
`interactive_resize_begin`), which is why it is not the default answer for a player that is
deliberately never focused.

If edge-dragging survives none of this, the last lever is dropping `prefer-no-csd`: a
whole-desktop change, every app drawing its own title bar, for one window's resize handles.

`XF86AudioNext` / `XF86AudioPrev` stay unbound. The keyboard sends them; skipping a track
was not asked for.

## What it collides with on this machine

- **fullscreen-focus.** Two independent mechanisms make a sticky PiP over a fullscreen game
  a non-goal for v1: niri hides floating windows under a focused fullscreen window
  (`is_floating_visible`), and the daemon mutes every stream that is not the focused
  fullscreen window's, which is precisely what a background PiP is. The audio half is
  fixable with an `exemptStreamPatterns` entry, but Firefox publishes one stream name for
  the whole browser, so the exemption would hand back audio for every tab and quietly undo
  the isolation that module exists to provide. Leave both alone; note it as Q1.
- **niri-desktops. UNTESTED, and this is the weakest claim in this document.** Switching
  workspaces parks the whole lane set on Virtual-1, including whichever lane holds the PiP.
  The daemon *should* repair that on the next `focused: true` activation in one call,
  because `Id` references cross outputs — but what was actually tested on 2026-08-17 was a
  hand-driven cross-output move by id, not a real workspace switch. Nothing has yet watched
  the plugin park a lane holding a player and pull it back. Do that first after the switch,
  and measure how the repair looks mid-switch against
  `../rendering/2026-08-10_niri-desktop-performance.md`'s numbers.
- **hide-spare-lane** and **workspace-layout**: nothing. Every move is by id, so neither the
  spare-lane filter nor a preset's reshuffle can misdirect it.
- **Session recovery** is off, so no PiP is restored across a reboot. Correct for a video.

## What is built but not yet proven

Everything measured on 2026-08-17 was measured against a **hand-started binary with
hand-passed arguments**. Two things therefore remained unproven, both pending the first
`nixos-rebuild switch`:

1. ~~**The systemd unit has never run.**~~ **RESOLVED 2026-08-23.** `sticky-windows.service`
   is `active (running)` as a user unit, started 06:13:44 from the store path with the
   rendered arguments (`--match {"title":"^Picture in picture$"} --park-output DP-1`). The
   `ExecStart`, the `PartOf`/`After=graphical-session.target` ordering and `Restart=on-failure`
   are exercised. A user service that fails at login still fails quietly, so
   `systemctl --user status sticky-windows` stays the first check.
2. **The workspace-switch recovery is still inference** (see the niri-desktops note above).
   Following across LANES is confirmed in daily use as of 2026-08-23; what has never been
   watched is the desktops plugin parking a lane that holds the player and the daemon
   pulling it back. Those are not the same event.

The Firefox pref was in the same position, and it **never left it**: `policies.Preferences`
was written, no Firefox ever read it, and the browser was removed on 2026-08-23 with the
pref still unapplied. The behaviour it would have turned on — the player opening itself on
a tab switch — was also the only path that would have exercised `open-focused false`, so
that setting remains untested. Chrome reaches the same state through a per-site Auto
Picture-in-Picture permission rather than a global pref, which is not declared here.

## Phases

- **M0 — spike, no code. DONE 2026-08-17**, results above. With a PiP open: confirm `niri msg -j windows` reports title
  `Picture-in-Picture`; `niri msg action move-window-to-floating --id <w>`; then drive the
  socket by hand with the JSON above while switching lanes. What M0 is really measuring is
  whether the window *pops* into place after the switch animation and whether its floating
  position survives the move. If it looks bad here, it will look bad forever, and O3 becomes
  the honest answer.
- **M1 — window rule + Firefox prefs. DONE 2026-08-17; the prefs half VOIDED 2026-08-23.**
  The rule is in `config.kdl` and verified live (floating, 480×270, bottom-right); it now
  carries only the Chrome title match. Only ONE pref had turned out to be needed: Firefox
  153 already defaults `keyboard-controls`, `display-text-tracks`, `auto-close` and the
  urlbar button to true, and only `enable-when-switching-tabs.enabled` shipped false, so
  `browsers/firefox.nix` set that one and nothing else. It never took effect — it was still
  waiting on a switch when the browser was removed.
- **M2 — the daemon. DONE 2026-08-17.** `desktop/niri/sticky-windows/`, enabled on the host,
  builds (so flake8 passed) and was verified by running the built binary: it follows every
  focused activation, syncs on start, and refuses to follow onto a declared parking output
  (tested by declaring DP-3 as one and watching it correctly do nothing).
- **M3 — optional bind.** `Mod+Shift+P` to add or drop the focused window from the sticky set
  at runtime, i.e. make any window follow you, not only the PiP.
- **M4 — deletion.** When niri ships `open-sticky`: delete the module, add the rule line,
  keep this document as the record of why the daemon existed.

## Risks

- ~~**R1 — the pop.**~~ RESOLVED by M0: 0.2–0.9 ms, event to acknowledgement. There is
  still no "lane is about to activate" event, but at this latency it does not matter.
- **R2 — the overview.** Walking lanes with the overview open fires an activation per lane;
  the PiP would then chase the cursor around the overview. `OverviewOpenedOrClosed` is
  available to suppress moves while it is open and settle once on close. Decide in M2.
- ~~**R3 — floating position after a cross-output move.**~~ RESOLVED by M0: niri keeps
  floating positions per output and restored the player to the exact pixel on return.
- **R4 — the title match breaks on a browser update, OR on a language change.** The rule is
  an English string the browser takes from its UI locale. Changing Chrome's language breaks
  the match exactly as an upstream rename would, and is likelier. The failure is silent and
  total: the player opens tiled and never follows. The check (`niri msg -j windows`) is
  noted in the module header and the option description, exactly as the steam_app rule does
  it. **Sharper since 2026-08-23:** with Firefox gone there is one match left, and it is
  title-only because Chrome's player carries no app-id — so there is no second field to fall
  back on and no second rule to notice the breakage.

## Open questions

- **Q1** — Is "PiP over a fullscreen game" part of the want, or was this only ever about
  ordinary lanes? It is the one answer that changes the design (O1 → O3), and after D4
  it is the ONLY thing that would reopen O3: a stationary player during the slide is no
  longer a reason, since the slide is wanted.
- **Q2** — Should the daemon be generic from day one (any matched window follows you:
  a Zoom control strip, a webcam preview, a timer) or PiP-only until a second case turns up?
  The mechanism is identical either way; only the default of `matchPatterns` differs.
- **Q3** — `auto-close.enabled`: should the PiP vanish when the video ends, or stay as a
  window you dismiss? macOS keeps it. Firefox 153 defaulted to closing it and the repo
  inherited that; the one-line override lived in `browsers/firefox.nix` and is gone with it.
  **Reopened for Chrome 2026-08-23**, where the behaviour and whether it is declarable at
  all are both unmeasured.

## Next action

~~`nixos-rebuild switch`, which starts the user service.~~ **Done. Nothing outstanding.**

The switch has run, `sticky-windows.service` is active, and the whole want was confirmed
working in daily use on 2026-08-23: the player floats, follows you across lanes, does not
tile, resizes by dragging its edge, and pauses from the keyboard. Closing this out.

Two things stay open, neither blocking and neither worth chasing on its own:

- **The desktops-plugin parking recovery has never been watched** (see "What is built but not
  yet proven"). Lane-to-lane following is proven; a parked lane being pulled back is not.
- **`open-focused false` is still untested.** The only behaviour that would have exercised it
  was the Firefox pref that never applied, and Chrome reaches the same state through a
  per-site Auto Picture-in-Picture permission that is not declared here.
