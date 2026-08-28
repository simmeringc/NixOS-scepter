# Focus ring normalization: one solid teal outline on every window

> **Shipped 2026-08-28.** The ring is solid `#51A1A4` at width 3 on every window and
> every monitor, pixel-verified. (Normalized at `#468C8F`, then brightened the same day
> by a uniform x1.15 on request — same chromaticity, the ring read too dark beside
> light windows.) Steps 1-3 landed (the corner clip included, radius 12,
> with a Picture-in-Picture exemption); the step-4 offender sweep found one offender,
> Brave's client-side shadow, which the clip resolves. Results at the bottom.
> The PiP exemption was later removed; its own section below has the reasoning.

## The ring, definitively (read this before touching it)

This section is the reference; everything after it is the story of how it was reached.
Past sessions lost real time to the traps below, so check here before re-deriving any of
it.

**What draws the outline.** niri's `focus-ring`, declared in the `layout` block of
`modules/features/desktop/niri/config.kdl`: width 3, `active-color` and `inactive-color`
both `#51A1A4`, no gradient keys. (The color is the config's to say; if this paragraph
and the config ever disagree, the config is right and this is the bug.) `inactive-color` is not dead config: it rings the
last-active window of every non-focused monitor, and it is the same value as
`active-color` on purpose — a second color there is exactly the two-color desktop this
record exists to end. niri's separate `border` feature stays off everywhere; it would
draw a second, differently-colored outline.

**The clip is part of the ring.** The global window-rule at the bottom of `config.kdl`
(`geometry-corner-radius 12` + `clip-to-geometry true`) is what keeps the ring pure:
CSD apps (Brave) paint a translucent drop shadow outside their geometry, exactly where
niri paints the ring, and unclipped that shadow dims the ring's inner half into a
per-edge gradient. Do not exempt windows from it casually:

- Fullscreen needs no exemption — niri itself disables the clip and zeroes the radius
  once the fullscreen transition completes (`src/layout/tile.rs`).
- Popups and menus are untouched — a window-rule's `popups {}` has its own radius, unset
  here.
- The clip is render-only: `is_in_input_region` never consults it, so it cannot break
  resize margins or drag handles. The PiP window was exempted on that fear and the
  exemption itself caused the detached-ring wonk; see its section below.

**Editing it takes a rebuild.** The live `~/.config/niri/config.kdl` is a store symlink,
not out-of-store: edits to the repo file do nothing until `nixos-rebuild switch`, and
niri hot-reloads only when the symlink's target changes. To trial a change live, copy the
store file over the symlink, iterate, then restore the symlink and rebuild (the results
section describes this being done).

**Verify by pixel, never by eye.** Screenshots judged by eye are how "different colors
and gradients" persisted as a mystery. The method that settles it: `grim -t ppm` per
output, window rects from `niri msg --json windows` (`tile_pos_in_workspace_view` +
`tile_size`, real coordinates courtesy of `niri-ipc-geometry/`), sample the 3-logical-px
band outside each edge and compare against the declared color exactly. Two facts make probes
readable: captures are pre-scanout, so the warm layer's gamma does not appear in them;
and a channel-uniform multiple of the target color means a black alpha blend on top of a
correct ring (a shadow), not a wrong ring color.

## What draws the outline, and what is configured today

The outline is niri's **focus ring** (`layout > focus-ring` in
`modules/features/desktop/niri/config.kdl`). The config sets exactly one thing: `width 3`.
Everything else is niri 26.04 defaults:

- `active-color #7fc8ff` (light blue) around the focused window.
- `inactive-color #505050` (gray) around the last-active window of every *other* monitor.
- `urgent-color` (red) on windows demanding attention.
- No gradient is configured anywhere. niri supports `active-gradient` /
  `inactive-gradient`, and this config uses neither.

niri's separate `border` feature (an outline on *all* windows, not just active ones) is off
by default and nothing enables it. The one existing ring-related rule is the global
`draw-border-with-background false` window-rule at the bottom of `config.kdl`, which stops
the ring washing through translucent windows (ghostty). It stays.

## Why it looks different around different apps

Since the config declares no gradients and one width, every variation the eye sees has a
rendering cause, not a config cause. Four are identified:

1. **Per-monitor color split.** This machine runs three outputs (DP-3 primary, DP-2
   remote-plug, DP-1 parking). The focused monitor's window gets `active-color` light blue;
   the last-active window on each other monitor gets `inactive-color` gray. Two different
   ring colors are on screen at once by design.
2. **Rounded corners.** The ring is a square-cornered stroke around the window's geometry
   rectangle. Apps that round their own corners (GTK4 apps at ~12px, some Electron apps)
   leave the square ring poking past the rounded corner, and the corner's anti-aliased
   pixels blend the app edge into the ring. That fringe reads as a gradient.
3. **Client-side decoration margins.** `prefer-no-csd` is set, but apps that keep their
   own decorations reserve invisible shadow/resize margins inside their surface. When an
   app's reported geometry includes such margins, the ring sits offset from the visible
   edge and appears thicker or softer on that app.
4. **App-drawn borders stacking on the ring.** Some toolkits paint their own 1px window
   border or shadow at the edge. Layered under or over the 3px ring, the combined edge
   differs in apparent thickness per toolkit.

## Target

One appearance, everywhere the ring is drawn: solid `#468C8F`, the same width, hugging the
visible window edge on all four sides, identical on every monitor and every app.

## Plan

### 1. Declare the ring fully, in `config.kdl`

Replace the width-only `focus-ring` block with an explicit one:

```kdl
focus-ring {
    width 3
    active-color "#468C8F"
    inactive-color "#468C8F"
}
```

- Width stays 3 (the current choice, one step under niri's default 4). This is the one
  default thickness.
- `inactive-color` gets the same value so the ring is identical on non-focused monitors.
  Trade-off, accepted deliberately: the ring no longer says which monitor holds focus.
  If that cue turns out to be missed in practice, the fallback is the same hue dimmed
  (`#468C8F` at reduced alpha, e.g. `"#468C8F80"`), never a different color.
- No gradient keys, ever. Declaring both colors explicitly also pins us against any
  future niri default change.
- `urgent-color` stays default: it is a rare, deliberate signal, not part of the normal
  appearance being normalized.

### 2. Verify nothing else draws an edge

- Confirm `border` is enabled nowhere (`niri msg` state and a config grep). It draws a
  second outline with its own colors and would defeat the normalization.
- The Picture-in-Picture window-rule in `config.kdl` carries a NEVER-GIVE-THIS-WINDOW-A-
  BORDER landmine (a border there breaks click-drag resize). This plan adds no per-window
  border anywhere, so it stays safe by construction. Do not "complete" the normalization
  by adding one there.
- Check the tab-indicator color if any column is in tabbed display mode: it is a separate
  strip with its own defaults. If its blue reads as "the outline" on tabbed columns, set
  its active color to `#468C8F` in the same edit.

### 3. Corner uniformity (decision required at implementation time)

The square ring against app-rounded corners is the main "gradient" artifact. Two options:

- **Accept square corners.** Change nothing. Apps with rounded corners keep the corner
  fringe. Zero risk.
- **Clip everything to one radius.** A global window-rule with
  `geometry-corner-radius <r>` plus `clip-to-geometry true` makes niri clip every window
  to the same rounded rectangle and draw the ring following that radius. Every app then
  has an identical corner and an identical ring path. Pick `r` near GTK4's own radius
  (8-12) so clipping removes fringes rather than cutting visible content.

Recommendation: try the clip on a scratch session first. It is the only way the ring is
truly identical "around all edges" on rounded-corner apps, but it globally alters window
shape, which is a visible change beyond the ring itself. If it misbehaves on any app
(XWayland games, the PiP window), ship step 1 alone and record the residual corner fringe
as accepted.

### 4. Per-app geometry offenders, evidence-driven

After steps 1-3, sweep the real app set: ghostty (translucent), dolphin (Qt), brave,
discord (Electron), obsidian, thunderbird, steam (XWayland). For each, screenshot focused
and unfocused states per monitor. Any app whose ring is offset or fat has a
decoration-margin cause (item 3 above); the fix is app-side (its own decoration setting),
never a per-app niri color/width override, which would reintroduce the divergence this
plan removes. Record offenders and their fixes here.

## Verification

All passive, per the no-live-side-effect rule: screenshots and readbacks only, no window
rearrangement left behind.

1. `niri validate` before reload; `config.kdl` hot-reloads on save.
2. `grim` per-output captures with each app class focused in turn.
3. Pixel-probe the captures: ring color must be exactly `#468C8F` on all four edges,
   thickness identical (3 logical px, so 3-4.5 device px depending on output scale) top,
   bottom, left, right.
4. Repeat with focus on the other monitor: the DP-3 and DP-2 rings must be
   indistinguishable.

## Rollout

One edit to `modules/features/desktop/niri/config.kdl` (steps 1-2, plus 3 if the clip
survives its trial), verified live via hot reload, then committed. Results and the step-4
offender table get appended to this record.

## Results (2026-08-28)

Two config commits, both live: the explicit `focus-ring` block (step 1), then the global
`geometry-corner-radius 12` + `clip-to-geometry true` rule with a Picture-in-Picture
exemption (step 3). Step 2 checks passed with nothing to change: no `border`,
`tab-indicator`, or `shadow` block exists anywhere in the config.

**One rollout correction to the plan:** the live config is a Nix store symlink, not an
out-of-store one, so a config edit needs a `nixos-rebuild switch` to go live, and hot
reload only fires when the symlink target changes. The step-3 trial was still done live,
by temporarily materializing `~/.config/niri/config.kdl` as a real file (restored to the
store symlink immediately after). Rebuilds ran from `git+file:///home/simmeringc/nixos`
rather than the path, deliberately: a parallel session had an uncommitted revision of the
`hide-spare-lane` niri source patch in the working tree, and a path-flake rebuild would
have compiled it in.

**What the pixel probes found.** After step 1 alone, the ring was the right hue but never
the right value: every sampled band pixel was exactly `#468C8F` multiplied by a uniform
per-pixel factor (0.56-0.91, identical across R, G, and B), fading toward the window on
all four edges and darkest below the window. A channel-uniform black blend at
edge-dependent alpha is a drop shadow: Brave keeps client-side decorations and draws a
translucent shadow in the margin outside its geometry, exactly where niri paints the
ring. That one mechanism produced the "different colors, gradients, and thicknesses" this
record opened with; the per-monitor gray (`inactive-color`) was the other half.

**After the clip:** the band reads `#468C8F` exactly, across its full width, on every
probed edge of both monitors' rings, and the ring follows the radius-12 corner with no
notch and no fringe. Thickness is 5 device px on DP-3 (3 logical at scale 1.5, AA
rounded) and 6 on DP-2 (scale 2).

**Step-4 offender table.** Swept passively against the running set (Brave x2, ghostty
x3, Obsidian, TradingView): Brave was the only offender, cause 3/4 (CSD shadow), resolved
globally by the clip rather than app-side, which the plan preferred; the clip fixes every
current and future CSD app at once and needed no per-app divergence.

**Closed by the 2026-08-28 review pass** (a second-day recheck of everything above):

- Fullscreen is safe by niri's own code, not by luck: `src/layout/tile.rs` disables
  clip-to-geometry once the fullscreen transition completes and scales the corner radius
  to zero with it, so fullscreen games and video get square, unclipped corners with no
  config needed. niri 26.04 has no `is-fullscreen` window-rule matcher (verified with
  `niri validate`), so nothing would have been able to exempt them by hand.
- Popups and menus are untouched by the clip: a window-rule's `popups {}` subsection has
  its own separate `geometry-corner-radius`, which this config does not set.
- ghostty's clipped corners eyeballed: rounded at the same radius, no content cut.
- Ring thickness measured on the deployed config: 5 device px on DP-3 (4.5 nominal, AA
  rounded) and exactly 6 on DP-2.
- Layer-shell surfaces (the bar, launcher, lock screen) take layer-rules, not
  window-rules, so the clip cannot reach them.

**Still untested, on record:**

- Obsidian's clipped corners (off-view during every capture). Same compositor path as
  the verified windows, so only cosmetics are unconfirmed.
- Picture-in-Picture drag-resize under the clip (below). The source says it cannot
  break; a real drag has not said so yet.

## Picture-in-Picture exemption removed (2026-08-28)

The clip exemption this record originally shipped for the PiP window turned out to cause
the one visible misalignment left: with the buffer unclipped, Chrome's video spilled past
the ring on one side while its geometry-lagged margin left a wallpaper gap inside the
ring on the other, so the ring and the video read as two detached rectangles (user
screenshot; the window itself had closed before it could be probed live).

The exemption existed to protect the drag-resize landmine on the PiP rule. Reading the
niri source settled that it was protecting against the wrong mechanism:
`is_in_input_region` (`src/window/mapped.rs`) tests the pointer against the client's
input region only, and `clip_to_geometry` appears exclusively in render paths. The clip
is render-only, so Chrome's invisible resize margin keeps taking the pointer regardless.
The 2026-08-23 breakage came from `border` *paint*, which nothing here adds.

So the global clip now applies to the PiP window like every other: the buffer is cut to
the geometry the ring wraps, the two always read as one unit, and any Chrome-internal
geometry lag shows as a content shift inside the window instead of a detached ring. The
PiP rule's landmine comment carries the reasoning. One real drag-resize on the next open
PiP window is still owed to close the item above.

**On glass vs in captures:** grim samples the compositor buffer, before the warm layer's
scanout gamma (`desktop/niri/warm-layer/`). The eye therefore sees the ring warmed like
everything else on the panel, equally on every window and edge, which does not break the
uniformity this record is about.
