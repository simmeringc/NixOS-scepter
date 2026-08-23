# Feature: quick-switcher rebuild — tap to flip, hold for the map

## Metadata
- timestamp: `2026-08-22T17.56.38`
- spec_type: `feature`
- spec_number: `003`
- description: `quick-switcher-rebuild`
- status: planned; phase 1 (parking the old chords) applied 2026-08-22, rebuild not
  begun
- subject: `modules/features/desktop/niri/config.kdl` (binds),
  `niri-desktops/plugin/Main.qml` and `DesktopWindowsProvider.qml` (session logic,
  providers, dormant visual switcher), `switcher-cycle/` (noctalia LauncherCore
  patch)

## Problem Statement

The hold-to-cycle switcher chords (Alt+Tab, Alt+Shift+Tab all-desktops, Hyper+Tab
this-desktop) fail three ways, and the first is structural:

1. **The wheel walks the wrong order.** DesktopWindowsProvider pins the bare menu
   to stable window-id order (`items.sort((a, b) => a.id - b.id)` — creation
   order), rotated around the anchor. A tap therefore lands on the *next-created*
   window, not the last-used one, and deeper steps interleave desktops in an order
   that matches neither recency nor the desktop strip. The comment chose id order
   so the wheel would be "predictable from the windows themselves", but window
   creation order is not something anyone remembers; the result reads as random
   and you are lost within two steps.
2. **A tap flashes the menu.** The session opens the real launcher
   (openWithoutAnimation) on the first press, so even a clean tap renders the menu
   for the tap's duration. Worse, a tap faster than the launcher's keyboard grab
   loses the Alt release and strands the menu open — documented in Main.qml as a
   known hole, observed regularly in use.
3. **As a searchable list it is redundant.** It opens the same `>win` / `>dwin`
   providers the static menus (Mod+Alt+Space, Mod+Ctrl+Space) already serve, with
   typing-to-filter and everything. Two entrances to one list.

## What Windows and macOS actually provide

The surface being distilled, from both systems:

- **Windows Alt+Tab**: per-window, strict most-recently-used order, thumbnails,
  hold to browse, release commits, tap flips between the last two windows.
  **Win+Tab** is the persistent overview with the virtual-desktop strip — our
  Mod+D already covers that role.
- **macOS Cmd+Tab**: per-app MRU, hold to browse, a quick tap flips to the
  previous app with the HUD barely rendering. **Cmd+`** cycles the focused app's
  windows — our Mod+Grave already covers that role and stays.

The invariant both share and the current chords never had: **tap = instant flip
to the most recent, hold = browse a visual list, and the tap costs no UI.** The
thing neither does well is orient the list against virtual desktops — Windows
scopes to the current desktop, macOS ignores Spaces order entirely. This system
has a strong spatial representation (the bar strip, the overview, the workspace
manager) and the switcher should reuse that map instead of inventing a third
ordering.

## Decisions

- D1 — **Remove Alt+Tab, Alt+Shift+Tab, Hyper+Tab now** (phase 1, applied). Left
  unbound on purpose so the chords fall through to the focused app — apps keep
  their native Alt+Tab behavior (IDE switchers, VMs, games). First landed as
  swallowed no-ops the same day, unbound on reflection: the Mod+Shift+Grave
  lesson (bind to consume) is the remedy if a specific fall-through misbehaves,
  not a default. Search stays on the static menus; same-app cycling stays on
  Mod+Grave; the overview stays on Mod+D.
- D2 — **The quick switcher moves to Mod+Tab / Mod+Shift+Tab**, which config.kdl
  has deliberately kept unbound. The chord is clear of the mac-keys exact-match
  Super rewrites and of app tabbing.
- D3 — **Tap = instant MRU flip, zero UI.** The first press dispatches
  `focus-window --id <mru-previous>` immediately; nothing renders unless the
  session lives past a show delay (~180ms). No render on tap means no flash,
  structurally rather than by tuning animations.
- D4 — **Hold = the map.** A compact representation of the desktop strip:
  desktops in bar order, each desktop's windows as cards grouped under it (lane
  order within a desktop, id order as the tiebreak — column position is not in
  the model). The layout is spatially truthful and never reorders; the highlight
  walks in MRU order across it, so every step shows where it lands in the same
  mental model the bar and overview use. Parked windows excluded (readModel().real,
  the visualSwitcher precedent). Live thumbnails where a foreign-toplevel handle
  matches (matchToplevel + ScreencopyView, already proven in the plugin).
  - O1 spatial map + MRU walk — chosen.
  - O2 Windows-style MRU strip with desktop badges — rejected: the layout has no
    stable anchor, which reproduces the lostness.
  - O3 spatial map + spatial walk — rejected: the first hop must be recency or
    tap-to-flip is wrong, and a spatial walk makes multi-tap unpredictable.
- D5 — **An invisible keyboard grab from the first press is the mechanism.** niri
  binds cannot observe modifier release, which is why the old design borrowed the
  launcher's grab and why the dormant visualSwitcher fell back to timer-commit.
  The rebuild takes an exclusive grab (the overview-grab precedent) on a surface
  that renders nothing until the show delay. The grab's first modifiers event
  reports whether Mod is still held, so:
  - release before the delay → tap; the flip already stands, nothing ever renders;
  - release that beats the grab entirely → the grab comes up, sees Mod not held,
    ends the session silently — the stuck-menu class dies structurally;
  - Mod held at the delay → the map renders; further Tab presses step (the grab
    handles them directly, like the overview grab re-dispatches its keys);
    Mod release commits, Enter commits, Escape cancels.
  A 900ms idle watchdog (visualSwitcher's commit timer, repurposed) is the
  failsafe: a wedged grab or lost release can linger the map briefly, never
  strand it. If the invisible grab proves flaky in practice, the fallback design
  is pure timer-commit with the map rendering only from the second press —
  degraded (hold-Mod-alone shows nothing) but strand-free.
- D6 — **Build by generalizing the dormant visualSwitcher**, not by patching the
  launcher session machinery further. It already owns the MRU tracker (`mruIds`
  via onActiveWindowChanged), preview matching, timer-commit, and
  first-press-previous semantics. MRU updates are suppressed during a session and
  recorded once at commit, so browsing does not scramble the recency order.
- D7 — **Retire the old machinery once the rebuild lands**: switcherChord, the
  presel enforcement, switcherTapPending, the switcherState debug IPC (replaced by
  a state probe for the new session), the provider's wheel rotation and
  cycleNeighbors, and the switcher-cycle LauncherCore patch (windowMenu never sets
  cycleSession, so nothing else uses it). The static menus keep the providers.

Trade-off, stated: in a held session the first press has already flipped focus
once, so the window behind the map is the MRU-previous one, not the origin. That
is the price of the instant tap, and it is cosmetic — N presses land N deep in
the MRU walk whether or not the map got a chance to render.

## Phases

- **Phase 1 — remove** (applied 2026-08-22, sibling commit): config.kdl drops the
  three binds; the chords fall through to apps. No plugin changes.
- **Phase 2 — flip**: Mod+Tab / Mod+Shift+Tab → a plugin quick-switch verb.
  Fresh-anchor validation per press (the cycleSameApp detached one-shot pattern),
  mruIds filtered against the live window set, dispatch, done. State-probe IPC for
  passive verification. If MRU has no live second entry (fresh shell), open the
  map instead of guessing.
- **Phase 3 — map**: the show-delay grab surface and the strip map (BarWidget /
  workspace-manager layout idioms), release/Enter/idle commit, Escape cancel,
  thumbnails.
- **Phase 4 — retire** (D7), plus config.kdl comment cleanup.

Phase gating: Main.qml and the provider are mid-rework by the workspace-manager
work (spec 002) — phase 1 touches config.kdl only for exactly that reason, and
phases 2–4 coordinate with or follow that work settling.

## Risks

- R1 — dead niri event stream → stale mruIds and model (the documented
  failure mode that pushed cycleSameApp to detached one-shots). Mitigate: fresh
  anchor probe per flip, refresh pair at map open, MRU filtered against live
  windows at use.
- R2 — grab latency races. Mitigated structurally by D5 (the grab reports
  modifier truth on arrival) and the idle watchdog floor.
- R3 — collision with the in-flight Main.qml rework. Mitigated by phase gating.
- R4 — mruIds dies with the shell; first flip after a restart has no history.
  Mitigated in phase 2: fall back to opening the map, never a blind hop.
- R5 — a layer below niri swallowing Mod+Tab. mac-keys Super rules are
  exact_match and xremap carries no Tab rules today; verify statically before
  phase 2 (config grep, not live injection).

## Verification

Passive only, per the house rule; hands-on feel is the user's pass.

- Phase 1: `niri validate` on the live config; the three chords absent from the
  hotkey overlay listing.
- Phases 2–3: the state-probe IPC (session open/closed, anchor, MRU head) after
  scripted `niri msg` window focus changes; no synthetic input into the session.
