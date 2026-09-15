# Feature: quick-switcher rebuild — tap to flip, hold for the map

## Metadata
- timestamp: `2026-08-22T17.56.38`
- spec_type: `feature`
- spec_number: `003`
- description: `quick-switcher-rebuild`
- status: implemented 2026-08-22; IPC-verified with scripted focus changes (results
  at the end of this file); hands-on pass (release commit, Escape, tap render
  suppression, burst feel) pending
- subject: `modules/features/desktop/niri/config.kdl` (binds),
  `niri-desktops/plugin/Main.qml` and `DesktopWindowsProvider.qml` (session logic,
  providers, dormant visual switcher), `switcher-cycle/` (noctalia LauncherCore
  patch)

## Problem Statement

The hold-to-cycle switcher chords (Alt+Tab, Alt+Shift+Tab all-workspaces, Hyper+Tab
this-workspace) fail three ways, and the first is structural:

1. **The wheel walks the wrong order.** DesktopWindowsProvider pins the bare menu
   to stable window-id order (`items.sort((a, b) => a.id - b.id)` — creation
   order), rotated around the anchor. A tap therefore lands on the *next-created*
   window, not the last-used one, and deeper steps interleave workspaces in an order
   that matches neither recency nor the workspace strip. The comment chose id order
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
has a strong spatial representation (the bar strip, the overview, the lane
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
- D4 — **Hold = the map.** A compact representation of the workspace strip:
  workspaces in bar order, each workspace's windows as cards grouped under it (lane
  order within a workspace, id order as the tiebreak — column position is not in
  the model). The layout is spatially truthful and never reorders; the highlight
  walks in MRU order across it, so every step shows where it lands in the same
  mental model the bar and overview use. Parked windows excluded (readModel().real,
  the visualSwitcher precedent). Live thumbnails where a foreign-toplevel handle
  matches (matchToplevel + ScreencopyView, already proven in the plugin).
  - O1 spatial map + MRU walk — chosen.
  - O2 Windows-style MRU strip with workspace badges — rejected: the layout has no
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

## As built (2026-08-22)

Shipped in three commits: the parking (earlier the same day, then amended to plain
removal with app fall-through), the quick switcher (`feat(niri-desktops): quick
switcher on Mod+Tab`), and the retirement (`refactor(niri-desktops): retire
hold-to-cycle machinery`). Deviations from the plan above, and what forced them:

- **Phases 2 and 3 landed as one commit.** The session core and the map share one
  state machine; an interim flip-only commit would have shipped a session with no
  way to render what `quickSwitchBack` needs on entry.
- **The flip picks its target from the plugin's model, not a per-press one-shot**
  (plan: the cycleSameApp pattern). A one-shot cannot return the MRU decision -
  recency lives only in the plugin - so the probe could only re-derive the same
  answer later. The flip dispatches instantly from model state; staleness is
  bounded by the event-stream reconnect layer, and the fresh-shell case (no MRU at
  all) opens the map instead of hopping blind, as planned (R4).
- **No thumbnails.** This Quickshell build's ScreencopyView rejects niri's
  foreign-toplevel handles ("capture source set to non captureable object") and
  niri's ext-image-copy-capture window path is not wired up in noctalia-qs 0.0.12
  - already known from the dormant visualSwitcher this design generalized. Cards
  are icon + title; revisit when the toolkit catches up.
- **Show and ghost mechanics.** QML exposes no way to poll "is Super still held"
  without a key event, so the map renders at the show delay (180ms) whenever the
  session is still alive, and the tap/hold discrimination rests on the grab seeing
  the Super release. A release that beats the grab entirely (sub-grab-latency tap,
  rare) leaves a ghost session: it dies on a 900ms no-event failsafe whose commit
  is a no-op re-focus. Once any interaction has been seen the failsafe is 2000ms -
  meaning a completely motionless hold longer than that auto-commits the current
  selection. Tunables, all in Main.qml: qsShowDelay 180, qsGhostClose 900,
  qsIdleClose 2000, qsBurstGap 60, qsBurstApply 140.
- **Steps arrive as repeated niri bind fires** (the compositor consumes the chord
  even while the grab holds the keyboard - the same fact the old launcher sessions
  relied on). Keyboard repeat is 200ms/50Hz here, so a held chord starts stepping
  at ~200ms; the burst throttle collapses the 50Hz stream to at most one applied
  step per 140ms. Tab release inside a session is invisible (niri suppresses the
  release of a consumed press), which is why holding Mod alone after one tap shows
  the map (at 180ms) but does not step.
- **Sessions are refused while the overview or the rename editor holds the
  keyboard** - contending exclusive grabs helped nobody.
- **The switcher-cycle patch stays, against D7.** Its premise was wrong: besides
  the now-dead cycleSession half, the patch gates the stock ">win" provider off
  (appLauncher.enableWindowsSearch), which is what keeps hidden-workspace windows
  from leaking into the static menus. Documented as half-dead in the module
  header; trim at the next noctalia bump that forces a rebase anyway.

### IPC verification (scripted focus changes, no synthetic input)

With 22 windows across the strips, MRU seeded by focusing 164 then 174:

- Forward entry: session active, anchor 174, walk [174, 164, ...] (anchor first,
  MRU next, spatial tail), index 1, focus flipped to 164 before any render. Both
  layers up: `noctalia-niri-desktops-quickswitch` (grab) and `-quickmap` (map, one
  per real screen).
- Ghost failsafe: with no keyboard on the session (IPC-driven), the session closed
  itself, committed the flip as a no-op, and recorded MRU [164, 174, ...].
- Backward entry: map immediately, index = walk tail (21), focus unchanged until
  commit.
- Step within a session: index advanced per verb call; idle failsafe then
  committed and closed.
- Original focus restored after the run; menus (windowMenu open/close over IPC)
  clean in the journal after the retirement.

Pending the hands-on pass: Super-release commit, Escape cancel to anchor, tap
render suppression under 180ms, autorepeat scroll feel, a parked (hidden-workspace)
flip target, and map layout at 9 workspaces.

## Revision: page order, always-on map (2026-08-22, after first hands-on)

The first hands-on pass overrode two of the plan's decisions, in the direction of
the original complaint ("not ordered the same way that we are representing our
workspaces"):

- **D4's walk is now O3, not O1** — the map's layout AND the walk are both page
  order: a workspace reads like a page (its lanes as rows, each lane's windows left
  to right), and finishing a page steps onto the next workspace. MRU walking made
  the highlight jump around the fixed layout, which read as the same lostness the
  wheel had. The first press still dispatches immediately - now to the spatially
  NEXT (Shift: previous) window - so a tap is an instant, deterministic hop.
  mruIds is still tracked and gated (cheap, correct), walked by nothing.
- **D3's no-render tap is gone** - every press shows the map at once, the macOS
  flash, explicitly wanted. The 180ms show delay and the render-suppression
  machinery went with it.
- **The map stays up while Mod is held, indefinitely** - it doubles as a windows
  overview without Mod+D. The 900ms/2000ms idle-commit failsafes are removed;
  what remains: a real keypress WITHOUT the Meta modifier closes a ghost session
  instantly (that is someone typing after a release that beat the grab - the
  event's own modifier bits are the discriminator the plan's D5 wanted and QML
  could not poll), clicks commit, Escape cancels, and a 45s absolute cap
  (qsSessionCap) backstops a wedged grab.
- **The map is structural now**: workspace pages 480px wide flow-wrapped against
  the screen, each page listing its occupied lanes as labeled rows (recorded
  laneOrder for hidden workspaces, real idx for the active one; laneDisplayName
  for titles, "lane n" fallback), two window cards per row, window count in the
  page header, active page ringed. Empty lanes and the niri spare stay out - the
  switcher is about windows; the workspace manager owns the shape.
- **A quickCancel IPC verb** joined quickSwitch/quickSwitchBack/quickState:
  scripted verification needs a way to end a session that has no keyboard, and
  it doubles as an emergency dismiss.

IPC-verified after the revision: page-order walk with the anchor mid-list and
forward/backward entries landing on its spatial neighbors, map up immediately,
steps advancing, a session still alive after 3.5s of idle (the stay-while-held
requirement), cancel returning focus to the anchor, focus restored after the
run. Hands-on still pending: release commit, Escape, ghost-typing close, burst
feel, the wrapped layout at many workspaces.

## Revision 2: live follow, scroll, every monitor (2026-08-23)

Second hands-on pass, four asks:

- **Focus follows every step, live.** qsStep dispatches focusWindowAnywhere on
  each applied step, not just the first hop - stepping onto a hidden workspace's
  page switches there in real time (the switching fence queues it), and the
  burst throttle already caps the dispatch rate under autorepeat. Commit is now
  effectively "stop here"; Escape still rewinds to the anchor. Verified: lane
  focus moved per step mid-session (DP-3#7 to #8 crossing a lane boundary) and
  rewound on cancel.
- **The map scrolls.** The frame caps at ~94% x 88% of the screen; inside it a
  Flickable owns the overflow in both axes, and every selection change reveals
  the selected card (mapToItem + clamped contentX/Y), so keyboard steps can
  never walk off-screen.
- **Other outputs are pages too.** niri lanes are per-output, and the
  switcher previously only walked realName + park - windows on the TV were
  unreachable. Every other non-park/non-stream output now becomes its own page
  after the workspace pages ("out:<connector>", titled by connector), its occupied
  lanes as lanes. Unexercised live: the TV was disconnected during
  verification (walk 28/30 windows, the 2 on the stream plug excluded by
  design); the map already mirrors on every non-park/non-stream screen via its
  Variants, which covers "fire it on the other monitor and it shows there".
- **Notifications on every monitor** (noctalia-notifications.nix): monitors =
  [], Noctalia's "every screen". Applied live with the same jq the login
  oneshot runs; the module change itself rides the next rebuild (the oneshot's
  ExecStart is a baked store path). Accepted costs, documented in the module:
  cards on the invisible parked DP-1 (harmless) and on the streaming plug (a
  card can appear over a Moonlight session - revisit if it annoys). The old
  primary-only pin could not be widened to "all real screens" statically
  because the TV's connector name is not boot-stable.

Still pending hands-on: the TV page (needs the TV connected), release-commit /
Escape / ghost-typing feel, and the scroll behavior past one screenful.

### Amendment: the stream output is a monitor here (2026-08-23)

Revision 2 excluded the stream output from both the map's screens and the walk,
inheriting the plugin's ignore-the-stream doctrine. Wrong scope: that doctrine
protects realName and the healing passes, but DP-2 is a real monitor to the
person on the Moonlight side. Three changes:

- DP-2's occupied lanes are an output page like the TV's, so the walk runs
  the main screen's pages first, then the other monitor's windows left to right
  (verified: its window ids sit at the walk's tail).
- The map's screen filter drops only the parking output now - the map draws on
  DP-2 too (verified: quickmap layers on DP-3 and DP-2).
- The grab moved off sessionScreen: an exclusive-grab layer only receives keys
  on the FOCUSED output (the rename-capture lesson), and a Moonlight session's
  focus lives on the stream output while sessionScreen deliberately never does -
  the Super release would have been invisible from the Mac. The grab now sits on
  the output holding the keyboard at session start, sessionScreen as fallback.
  Needs a hands-on check from the Moonlight side.

## Revision 3: per-screen scope (2026-08-23)

The cross-output walk (revision 2's amendment) lasted one hands-on look. The
switcher is per-screen now:

- **Scope = the screen holding the keyboard.** The main output walks its workspace
  strip (hidden workspaces included - they are what that screen represents); any
  other output walks its own windows only. The grab already sits on the scope
  output.
- **Every screen's map draws only its own content**, and a screen with nothing
  to show stays dark. Other outputs' pages are HEADERLESS - no connector names,
  no display info anywhere; the cards are the content. The strays page lost its
  "elsewhere" title the same way.
- quickState grew a `scope` field.

Verified over IPC: scope DP-3 with the DP-2 window ids absent from the walk,
quickmap layers on DP-3 (the strip) and DP-2 (its own page) simultaneously,
cancel back to the anchor. The Moonlight-side session (scope DP-2, grab on the
plug) still needs the hands-on pass.

## Revision 4: the forward tap flips back (2026-08-23)

The app chords (`focus-app`, desktop/niri/niri-focus-app.nix) learned to cross
workspaces the same day: `Mod+Shift+M` now travels to Thunderbird wherever it lives
instead of reading as a dead key. That made the missing half obvious - once a chord
throws you across the strip, page order has no notion of where you came from, so
getting back meant walking the whole ring.

So the forward chord's first hop is a recency flip now, and everything else stays:

- **Tap = back, hold = browse.** `Mod+Tab`'s first press lands on the most recent
  window that is in this walk and is not the one you are on (`qsFlipPos`). Every
  press after it steps in page order from wherever the flip landed, and the map is
  unchanged - browsing still reads like the layout, which is what the 2026-08-22
  revision was defending. Falls back to the spatial neighbour when recency has
  nothing to offer (fresh shell - mruIds dies with it), so a tap always moves.
- **`Mod+Shift+Tab` keeps the spatial previous.** "Back" has one destination;
  flipping on Shift too would spend a second key on the same window and leave the
  spatially previous one unreachable in a tap.
- **D3 is therefore back in force for the first hop, D4 for every hop after it.**
  Recorded here because revision 1 explicitly retired D3 and left mruIds "walked by
  nothing"; it is walked by exactly one thing again.

### The bug underneath it

The flip was wrong on its first hands-on run, and the cause was not the flip. A jump
to a window on a hidden workspace is TWO focus changes: the switch focuses the
destination's last-focused lane, then the deferred focus lands on the window that was
actually asked for. `updateMru` recorded both, so the intermediate window took the
head of recency and "back" went to a window that was never visited. Measured: focus
A, focus B a workspace away, recency read `[B, C, A]` where C is the scaffolding.

`updateMru` is now gated on `pendingFocusWindowId` for exactly the span between the
two, the same way it is already gated on `qsActive` during a browse. The gate carries
a 2s staleness check (`pendingFocusAtMs`): a switch whose display goes offline
mid-hop would strand the id, and a permanently gated MRU fails silently. After the
fix the same sequence reads `[B, A, ...]`.

### Verified

Over IPC, with Thunderbird on workspace 1 and a Chrome window on workspace 2:

- focus Chrome, then focus Thunderbird a workspace away -> `mru` head is
  `[thunderbird, chrome, ...]`, no intermediate.
- one `quickSwitch` -> index 14, the Chrome window, workspace 2 active again: the
  tap crossed back on its own.
- `quickCancel` -> back to workspace 1.

The commit-on-release path is unchanged (`qsCommit` records whatever the selection
sits on), and `Mod+Shift+Tab`'s first hop is untouched code.

## Revision 5: Alt+Tab was never ours, and the walk is sequential again (2026-08-25)

Two findings, one of which invalidates a decision this document has carried since D1.

### D1 was never true: niri owns Alt+Tab

D1 removed `Alt+Tab` / `Alt+Shift+Tab` / `Hyper+Tab` from `config.kdl` and recorded that
they would "fall through to the focused app". For Hyper+Tab that is correct. For the
other two it never was: **niri 26.04 ships its own most-recently-used window switcher on
Alt+Tab, and it is not a bind.** It lives in a top-level `recent-windows` node that
carries a `binds` block of its own (`next-window` / `previous-window`), so no edit inside
`config.kdl`'s `binds{}` could ever have unbound it, and the 2026-08-22 removal changed
nothing about that chord. Everything since has been written as if Alt+Tab were dead.

What it is, established by probing rather than by documentation:

- **The compositor draws it.** While it is up there is no new window in `niri msg
  windows`, no new surface in `niri msg layers`, nothing in `niri msg casts`, and
  `focused-window` reports null. The strings live in the niri binary itself
  (`src/ui/mru.rs`, `error rendering MRU to offscreen for fade-out`), which is also why
  it can show live thumbnails: it composites the window textures it already holds.
- **It has a scope selector.** A header row reads `Scope: All Workspace Output` with the
  mnemonics highlighted. Verified live: `S` cycles All -> Workspace -> Output, and `A` /
  `W` / `O` jump straight to one. The choice sticks.
- **Its config surface**, recovered with `niri validate` against candidate nodes:
  `recent-windows { off; previews { ... }; highlight { ... }; binds { Alt+Tab {
  next-window; } Alt+Shift+Tab { previous-window; } } }`. A bind there accepts
  `hotkey-overlay-title` and `allow-inhibiting`.

No `recent-windows` block is declared in `config.kdl`, deliberately: declaring one
replaces the defaults wholesale, and the defaults are what is wanted. The chords are
documented in `keybinds-below-niri.kdl` instead, which is the file for exactly this - keys
that work but cannot be a `binds{}` entry, and so could never reach the cheatsheet. Its
header said "everything handled BELOW the compositor"; it now also covers what niri owns
from another node.

Why this took a long time to find: every layer that could plausibly own a global Alt+Tab
was ruled out first (config.kdl byte-identical to the repo and Tab-free, xremap with no
Tab rule, no input-remapper, the niri-desktops session reporting `active: false`, no
switcher process, no new layer surface), and the obvious binary search missed it because
the UI strings are **split for mnemonic highlighting** - the binary holds `S`, `cope:`,
`A`, `ll`, `W`, `orkspace`, `O`, `utput` as separate strings, so `grep "Scope: "` finds
nothing and `grep "switcher"` finds nothing. Searching for `cope:` is what found it.

### Revision 4 is reverted: the first hop is spatial again

With a real MRU switcher one chord away, `Mod+Tab`'s recency flip was spending its first
press on the window Alt+Tab already reaches, and doing it worse - one hop of recency
against a true MRU walk. It also made the first step the one step that does not read like
the map, which is the complaint the 2026-08-22 revision existed to fix.

So `qsFlipPos` is gone and both directions are the page-order neighbour from the first
press onward: **Mod+Tab is the spatial half of window switching, Alt+Tab the recency
half.** `Mod+Shift+Tab` is unchanged code. `mruIds` and its `pendingFocusWindowId` gate
stay - one array assignment per focus change, and the only recency record on this side -
but nothing walks it again, as was the case between revisions 1 and 4.

### Verified

- `niri validate` clean on `config.kdl`; `keybinds-below-niri.kdl` parses with errors
  only on its two pre-existing non-bind lines (`RightCtrl`, `CapsLock`), none in the new
  section.
- Alt+Tab behaviour observed directly: overlay reproducible on the output holding the
  keyboard, absent when idle, absent for Alt alone and for Tab alone; scope keys as above;
  Escape closes it with focus unchanged.
- The `Mod+Tab` change is code-only and NOT live: the plugin deploys in-store
  (`~/.config/noctalia/plugins/sc-niri-desktops/Main.qml` -> the store), so it needs a
  rebuild and a shell restart. Same for the cheatsheet file. Hands-on pass pending.
  _Amended 2026-09-04: the in-store claim was wrong. `niri-desktops.nix` has linked every
  plugin file out-of-store since 2026-08-08 (aec60e6), so QML edits are live on a shell
  restart with no rebuild._

## Revision 6: the two switchers swap chords, and the map stops travelling (2026-08-25)

Revision 5 gave recency to niri and space to us but left them on the chords they happened
to be on. Same day, on the first hands-on look, both halves of that were wrong.

### Alt+Tab is ours, Mod+Tab is niri's

Alt+Tab is the chord a person reaches for when they mean "show me my windows and let me
pick one". That is the quick switcher's job, not the MRU switcher's, and putting the map
there is what makes it feel like the switcher on every other desktop. So:

- `config.kdl`'s `binds{}` now holds `Alt+Tab` / `Alt+Shift+Tab` -> `quickSwitch` /
  `quickSwitchBack`.
- A top-level `recent-windows { binds { Mod+Tab { next-window; } Mod+Shift+Tab {
  previous-window; } } }` moves niri's switcher off its default Alt+Tab. Declaring that
  block REPLACES the node's defaults rather than adding to them, which is how the move
  works and also means those two lines are now the whole set.

Two things fall out of that block that are worth knowing before touching it again:

- **The cheatsheet reads it.** The parser opens a binds block on any line that *trims* to
  `binds {`, so the nested block is parsed like the top-level one and both chords reach
  the sheet from `config.kdl` with their `hotkey-overlay-title`s. A `// #"Focus & Move"`
  header as the block's first line files them beside the quick switcher instead of in an
  uncategorised bucket. `keybinds-below-niri.kdl` therefore documents only the scope row
  (`S` / `A` / `W` / `O`), which is not a bind under any arrangement.
- **The modifier is named in the plugin's code, once.** The grab surface commits on the
  modifier release, and that release is the only way a chord's end is observable at all -
  no niri bind reports it. It watched `Qt.Key_Super_L/R/Meta` and now watches
  `Qt.Key_Alt`, with the ghost discriminator moving from `Qt.MetaModifier` to
  `Qt.AltModifier` alongside it. **Moving this chord again means editing that surface**,
  or the session never commits and hangs on until the 45s cap.

Hyper is not a hazard here even though xremap's Caps->Hyper asserts LeftAlt: niri matches
modifiers exactly, so Hyper+Tab is not Alt+Tab and still falls through to the app.

### Look first, then move

The switcher no longer moves anything while you browse. Three changes, one idea:

- **The opening press selects nothing new.** It draws the map with the highlight on the
  window you are already standing on. Both earlier designs hopped on that press - first to
  the most recent window (revision 4), then to the spatial neighbour (revision 5) - and
  both spent the press that OPENS the map on a move nobody had chosen yet. `dir` is
  deliberately unused on the first press: forward and backward open identically, and
  direction starts meaning something on the second press.
- **Steps move the highlight only.** Revision 2's live focus-follow is gone. It was added
  so stepping onto a hidden workspace's page switched there in real time, which sounded
  right and read as the screen being dragged through every workspace between here and the
  destination. The map exists precisely so you do not have to travel to look.
- **Release is the one focus change.** `qsCommit` was already the commit path; it is now
  the *only* dispatch in the session. Escape became free as a result - there is nothing to
  rewind, so `qsCancel` just closes - and the 45s cap's commit is a no-op re-focus rather
  than a real jump.

The trade-off recorded in the original design (that a held session leaves you looking at
the MRU-previous window rather than the origin) is gone with it: the window behind the map
is now always the one you started on.

### Verified

- `niri validate` clean on `config.kdl` with both nodes; the swapped layout validated
  standalone first, `hotkey-overlay-title` accepted on a `recent-windows` bind.
- `keybinds-below-niri.kdl` parses with errors only on its two pre-existing non-bind lines.
- Not live: `config.kdl` is an out-of-store symlink and hot-reloads, but the plugin is
  in-store. **Between saving this and rebuilding, Alt+Tab opens the old plugin build,
  whose grab still waits for a Super release that will never come** - the session hangs
  until Escape, an unmodified keypress, or the 45s cap. Rebuild and restart the shell.
  _Amended 2026-09-04: the plugin is out-of-store too (since 2026-08-08); a shell restart
  was the whole step, not a rebuild._
- Hands-on still pending: the Alt release committing, the first press not moving, stepping
  without travel, Escape, and the sheet showing both switchers after a cheatsheet refresh.

## Revision 7: the shell finishes what the compositor starts (2026-08-25)

`Mod+Tab` listed windows on other workspaces and could not go to them. Not a bug in
niri's switcher - a consequence of what a workspace IS here. Every workspace but the
active one is a set of lanes parked on the invisible output, so "focus that window" only
means something to this shell, which knows to bring the lanes over first. niri's switcher
commits with a plain compositor focus, which reaches the window on a display nobody can
see; the focus watchdog then yanks the keyboard home. Measured on the event stream:
`WorkspaceActivated 56`, `WindowFocusChanged 189`, and within the same breath both again
back where you started. Four seconds later nothing had moved.

**Any outsider hits this**, not just niri's switcher: a `niri msg action focus-window` on
a parked window, an app raising itself, anything that has a window id and no notion of
desktops. So the repair is general and sits at the focus event rather than at the chord:
`completeStrayLanding` runs before `updateMru`, and when a focus lands on a parked lane
that resolves to a desktop we manage, it re-issues the jump through
`focusWindowAnywhere` - the same path `Alt+Tab` has always used, which is why `Alt+Tab`
never had this problem.

**It is a PAIR, and shipping one half is worse than shipping neither.** The first attempt
added only the repair and was erratic: right desktop, wrong window, and on repeated jumps
random lanes. The reason is that a cross-desktop jump is two steps - switch, then focus -
and between them the keyboard is legitimately on the parking output, exactly the condition
the focus watchdog exists to undo. The two fought over the keyboard. The watchdog now
stands down for the span `pendingFocusWindowId` marks, bounded by the same 2s staleness
the rest of that machinery uses, so a jump that never settles still gets evacuated a
moment later.

`strayLastId` is the third piece: `readModel()` can lag a beat behind a switch and still
report the destination parked, which "completes" a jump that just completed. Latching the
id per window makes the repair idempotent.

### Verified

On the live desktop, with TradingView the only window on desktop 2:

- five raw `focus-window` hops - three within a desktop, two across - all landed on the
  window asked for, on its lane;
- `Mod+Tab` tapped three times in a row flipped 152 (desktop 1) to 189 (desktop 2) and
  back, correct every time;
- `Alt+Tab` unchanged: opens on the anchor (anchorPos 15 == index 15), steps, commits;
- six switch batches for six deliberate jumps - no loop.

One thing to know when testing this by hand: a second cross-desktop jump issued within
about four seconds of the first lands on the wrong lane. The switching fence is still
draining. It is not this repair - it reproduces on the unpatched plugin - and it is the
one loose end left here.

## Revision 8: niri reports the choice, the shell makes the move (2026-08-25)

Revision 7 made `Mod+Tab` cross workspaces by inferring intent from a focus event: when
focus landed on a parked lane, the shell finished the jump. It worked for a single jump
and could not be made to work for two. A second jump arriving mid-switch is
indistinguishable from the first jump's own scaffolding focus - same event, same shape,
and by then the workspace you just left is parked, so ITS windows look like destinations
too. Guard-stacking (`switching`, `runnerBusy`, `pendingFocusWindowId`, a per-window
latch) bought one case at a time and lost another; an attempt to carry the destination
through the switch queue fixed chained jumps and broke single ones into a double switch.
The signal genuinely is not there. **A focus event cannot carry intent.**

So the fix moved into niri, where the intent exists: `niri-mru-focus-command/`.

### The patch

One config node on the `recent-windows` node:

```kdl
recent-windows {
    focus-command "noctalia-shell" "ipc" "call" "plugin:sc-niri-desktops" "focusWindow"
}
```

When it is set, confirming the switcher runs that command with the chosen window's id
appended and **focuses nothing in the compositor**. `close_mru` returns the `MappedId`
alongside the `Window` (the id cannot be recovered from the window without a second
search of the layout), and `confirm_mru` branches on the command being empty. Empty is
the default and is stock behaviour, so dropping the patch degrades to upstream rather
than breaking: `Mod+Tab` keeps working within a workspace and stops crossing them.

**Reporting instead of doing is the point.** Focusing the window as well and letting the
shell fix it up afterwards is exactly revision 7, with the race intact. The command runs
once, carries an id, and the shell's `focusWindow` verb - the same `focusWindowAnywhere`
path `Alt+Tab` has always used, which is why `Alt+Tab` never had this problem - owns the
whole decision.

### What came back out

`completeStrayLanding` and its per-window latch are gone: the inference has nothing left
to infer. The focus watchdog's stand-down while a jump is in flight STAYS - that guards
this shell's own two-step jump (switch, then focus), which still puts the keyboard
transiently on the parking output, and it fixed a real "right workspace, wrong window"
case independent of where the jump came from.

### Bump risk

The patch touches `RecentWindows`/`RecentWindowsPart` in niri-config and
`close_mru`/`confirm_mru` in `src/niri.rs`, and it changes `close_mru`'s return type. A
niri bump that moves any of those fails the build loudly, which is the failure mode we
want; the silent one would be a config node niri no longer reads.

## State as of 2026-08-25 evening, and what a fresh session needs

Written as a handoff. Everything below is committed and pushed; **none of the niri half is
running yet.** _Amended 2026-09-04: handoff done. The patched niri is installed (`niri
validate` accepts the `focus-command` node on the installed 26.04) and the running session
postdates the 2026-09-03 reinstall, so the table's NO is a yes and the trap below no longer
applies._

### Where things are

| Piece | Committed | Live |
|---|---|---|
| `Alt+Tab` = quick switcher, opens in place, one move on release | `aac4d53` | yes |
| `Mod+Tab` = niri's recent-windows | `aac4d53` | yes |
| Seal strips the top-level binds block only | `08a9a6b` | yes |
| Seal writes `recent-windows { off }` | `0506ddd` | yes |
| `focus-command` niri patch + config + plugin cleanup | `5b4994a` | **NO** (yes since the 2026-09-03 reinstall) |

### The two steps that make it real

```sh
sudo nixos-rebuild switch --flake ~/nixos
```

then **log out and back in**. niri cannot swap itself in place, so the patched binary only
takes over at a fresh session. The plugin and `config.kdl` deploy out-of-store and are
already on disk; the shell reloads them on restart, which the relogin does anyway.

### The trap in the meantime

**Do not go fullscreen before relogging.** The running niri is unpatched and rejects
`config.kdl` outright (`unexpected node focus-command`), which it logs and then keeps its
last good copy - harmless on its own. But the seal restores the desktop by
`load-config-file --path ~/.config/niri/config.kdl`, and that load fails. The seal's own
generated config is fine (the whole `recent-windows` node is replaced by `off`, so the
new node never appears in it), so you can get INTO the cut-down bind set and not back out
of it until a config load succeeds. `Mod+Shift+F`, `Mod+D` and `Hyper+D` still work, so it
is recoverable, not a lockout.

### Verify after the relogin

- `Mod+Tab` tapped from a window on workspace 1 lands on the most recent window on
  workspace 2, and again to come back. This is the whole point of `5b4994a`.
- `Alt+Tab` opens with the highlight on the window you are already on, steps in page
  order, and moves only on release.
- Fullscreen something: neither chord opens a switcher, and coming out restores the
  desktop binds.
- Open the cheatsheet (`Mod+Shift+Slash`) and confirm both switchers appear under Focus &
  Move, plus the S / A / W / O scope row. Never confirmed by eye - the plugin's parse
  cache could not be read from outside.

### Open items, from a clear-eyes pass

None of these is shipped. They are ranked by what would bite first.

1. **A session opened with no anchor still commits somewhere.** When the focused window is
   not in the walk - a layer surface holds the keyboard, so `getFocusedWindow()` is null -
   `qsIndex` starts at 0, and releasing immediately jumps to the first card. That
   contradicts this document's own "the opening press moves nothing". Fix: record whether
   the session ever stepped, and make commit a no-op when there was no anchor and no step.
   Deliberately NOT written blind on the way out the door.
2. **niri's MRU can still record scaffolding, in one case.** The 750ms `debounce_ms`
   protects the normal path, but niri skips the debounce for a window focused for the very
   first time (`get_focus_timestamp().is_none()`). A never-yet-focused window serving as a
   destination workspace's landing lane would enter the recency order. Rare; the symptom
   would be `Mod+Tab` offering a window you never chose, shortly after opening a new one.
3. **`Mod+Tab` now depends on the shell being up.** `spawn` is fire-and-forget, so with
   noctalia-shell down the chord silently does nothing where it used to be pure
   compositor. The shell is restart-on-failure and the desktop already depends on it, so
   this is noted rather than a defect.
4. **The seal's strip is anchored at column zero.** Correct today and deliberately so, but
   if `config.kdl`'s top-level `binds {` were ever indented, `strip_top_level_block`
   returns None, the daemon logs a warning and does not swap, and the seal silently stops
   engaging. The failure is logged, not surfaced.
5. Two cross-workspace jumps under about four seconds apart still land on the wrong lane -
   the switching fence is draining. Pre-existing, reproduces without any of today's work,
   and it needs machine-speed input to provoke. An attempt to fix it by carrying the
   destination through the switch queue fixed chained jumps and broke single ones into a
   double switch; that attempt was reverted and is not in the history.

## Revision 9: the MRU shows more than two windows, and the scope stops sticking (2026-09-01)

Reported symptom: a window (Obsidian) was "not in Mod+Tab", suspected to be fallout from
moving a workspace between displays. Most likely neither the move nor the plugin: the
symptom was gone before it could be observed, but two separate defaults were each
hiding windows on their own, and both are one line of config each.

### The strip is a single row, and most of it is off-screen

`src/ui/mru.rs` lays every thumbnail out in ONE horizontal row and scrolls that row to the
selection (`compute_view_pos`, centred only when the whole strip fits). Card size is
therefore the entire question of how many windows the chord shows. With the stock
`previews` defaults (`max-height 480`, `max-scale 0.5`) on DP-3:

```
working width (2560 logical - 2 x 192px strut - gaps): 2144 px
strip width for the 19 windows open at the time:       7100 px
                                                       ~6 of 19 visible
```

The widest single card was Obsidian's own, at 853px - 40% of the working width for one
window. Anything more than a few steps back in recency is off the sides, which reads as
absent rather than distant, because nothing on screen says the row continues.

Now `previews { max-height 280; max-scale 0.35 }`, about 9 of 19. **Both dials are
needed**: `max-height` only binds the wide windows, while a 372px terminal is already
under it and is capped by `max-scale` instead. Lowering height alone stops helping around
9 cards. `PREVIEW_MIN_SIZE` (16px) is not configurable.

### Scope was sticky, and is now pinned per bind

The scope row is not just a runtime toggle: `MruAdvance` resolves it as
`scope.unwrap_or(window_mru_ui.scope())`, and the closed UI answers `scope()` with
`previous_scope`, written on every close. One press of `W` or `O` therefore keeps
filtering every later `Mod+Tab`, across the whole session, with no on-screen trace of why
windows on other workspaces stopped appearing.

`next-window` / `previous-window` take a `scope` property (`MruAction::NextWindow(Option
<MruScope>, MruFilter)`), so `{ next-window scope="all"; }` re-pins All on every open
while leaving S / A / W / O working while the switcher is up. `keybinds-below-niri.kdl`
said the choice sticks; it no longer does, and that line changed with this one.

### What was ruled out on the way

- **Bind collisions.** niri's `recent-windows` defaults also claim `Alt+Tab`,
  `Alt+Shift+Tab`, `Alt+grave`, `Mod+grave` and their Shift variants, and declaring a
  `binds` block only removes the keys it redeclares. Harmless: `make_binds_iter` chains
  `general_binds` first and comments that general binds take precedence, and `binds{}`
  claims all six anyway (the four Grave chords for dictation and same-app cycling).
  _Amended 2026-09-15: dictation moved to Ctrl+Grave / Ctrl+Shift+Grave, so `binds{}` no
  longer claims `Alt+grave`. The `recent-windows` node declares its own `binds`, which
  replaces that node's defaults outright, so the chord is unbound rather than handed back
  to the recency switcher._
- **`block-out-from`.** No rule matches `md.Obsidian`, so previews are not being blanked.
- **The fullscreen seal.** Not applied at the time.
- **Never-focused windows sort last.** `timestamp` is `Option<Duration>` and `None` orders
  after every `Some` under `t2.cmp(t1)`, and it is only ever set on focus. A window placed
  in the background (scaffold restore, the wslayout placement verbs, all of which
  deliberately do not steal focus) has no timestamp and pins to the far end of the strip.
  Not proven to be this report's cause and not fixed here, but it compounds the geometry
  above exactly. This is open item 2 of Revision 8's list seen from the other side.

### Verified

- `niri validate` clean on the edited `config.kdl`, including `scope="all"` on both binds.
- `cheatsheet-parse.py` output byte-identical before and after on `config.kdl` (126 binds,
  8 sections, no phantom section from the new comments) and clean on
  `keybinds-below-niri.kdl` (37 binds, 5 sections).
- **Live on save, no rebuild.** `~/.config/niri/config.kdl` resolves through the
  home-manager store link to the repo working tree (the out-of-store convention the
  README describes, and Revision 6 already relied on), and niri's watcher reloaded on
  every edit today - eight loads in the journal. The session that made this change
  wrongly reported it as needing a rebuild, three times, from a stale note; the tell it
  missed was the uneven-skyline report arriving minutes after 280/0.35 was saved, which
  could only have been live. Seen by eye: the skyline (which led to the correction
  below). Not yet confirmed by eye: `Mod+Tab` opening on All after `O` was pressed in a
  previous switcher session.

### Correction, same day: 280/0.35 stunted the small windows

Revision 9's values were wrong about which dial does what, and it showed immediately on
the first look: terminals and Dolphin rendered far smaller than the big windows, an
uneven skyline rather than a row. The two settings are not both width levers. max-height
is the row height. max-scale is the ZOOM cap, and it is the one a small window hits
first - a 456px-tall terminal at 0.35 stops at 160 tall while every big window fills the
280 row. That disparity is stock behaviour too (0.5 gives 228 vs 480), but 0.35
sharpened it, and the revision's "both dials are needed" comment was the mistake spelled
out: using max-scale for strip width shrinks precisely the cards that were already
smallest.

Fixed by inverting the roles: max-scale HIGH so every window can reach the row height,
max-height alone carrying the width. Now `max-height 220`, `max-scale 0.75`: with the
same 19 windows the strip is 4630px (vs 4547 at the bad values - the same ~9 cards
visible) and every card is 214-220 tall. max-scale still exists to stop genuinely tiny
windows rendering near 1:1; for it to bind at 0.75 a window has to be under ~300px tall,
which is a popup, and a popup rendering at three-quarter size is fine.

### Correction 2, same day: the gap between cards is 80px, not 16

Every strip width above undercounts. `GAP` (16px) is not the spacing between cards:
`Inner::thumbnails()` lays them out at `padding + GAP + padding`, where `padding` is
`highlight.padding` (30 by default) plus `BORDER` (2), so 80px between each pair. With 19
windows that is another ~1150px of strip. Corrected, same window set:

```
                          strip      visible
stock  480 / 0.5         ~8240 px    ~5 of 19
bad    280 / 0.35        ~5680 px    ~7 of 19
now    220 / 0.75        ~5770 px    ~7 of 19
```

The shape of the conclusion holds (uniform row, roughly half again as many cards as
stock) but "~9 of 19" in config.kdl and the a30f95e / 0657f0c messages was ~7, and the
comment is corrected. The one width lever not touched is `highlight { padding }`: at 30
a side it is 60px of every card's footprint, and taking it to 12 would fit about one more
card. Taken to 12 the same day on request: the ring keeps its colour and width and sits
tighter to the card, the gap between cards drops from 80px to 44px, and ~8 of 19 fit.

Two smaller wording errors fixed in the same pass: config.kdl called `highlight` "the one
child left undeclared" (so are `debounce-ms` and `open-delay-ms`), and the row-height
claim needs its caveat - a window wider than the screen's own aspect is bound by width
first and gets a shorter card.

### Correction 3, same day: 220 was too small to read

Seen by eye with everything live: at 220 the cards fit but the content in them did not
read. `max-height 300` now, `max-scale 0.75` and `highlight { padding 12 }` unchanged:
about 6 of 19 on screen, every card 292-300 tall. That is the readable size; it is still
a card more than stock (about 5), with a uniform row instead of the skyline. Width is now
spent on legibility on purpose, and the remaining off-screen cards are one Tab each away.
