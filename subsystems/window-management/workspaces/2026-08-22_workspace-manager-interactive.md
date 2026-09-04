# Feature: the workspace manager becomes interactive

## Metadata
- timestamp: `2026-08-22T16.45.00`
- spec_type: `feature`
- spec_number: `002`
- description: `workspace-manager-interactive`
- status: implemented and live 2026-08-22 through four passes; verbs verified over
  IPC and the create/save flows observed in real use the same evening (a
  user-created workspace and user-saved layouts appeared between passes). The one
  review-verified-only branch is moveLane's plugin-named-empty scaffold marking
- subject: `modules/features/desktop/niri/workspace-layout/` (app, CLI) and
  `modules/features/desktop/niri/niri-desktops/plugin/Main.qml` (mutation verbs).
  _Amended 2026-09-04: the app moved. Since 2026-08-29 the window is the Workspaces
  section of System Settings (`system-settings/app/workspaces/`, see
  `subsystems/system-settings/`); `workspace-layout/` holds the CLI (`wslayout.sh`) and
  presets only._

## Problem Statement

The Workspace Layout window was a read-only observer. The session's actual
arrangement — which workspace sits at which position, which lane belongs to
which workspace, which window sits where — could only be changed through keybinds
and per-pill gestures, one hop at a time. There was no escape hatch: no place to
see the whole topography and rearrange it directly, no way to reorder workspaces at
all, and the position-is-label invariant (labels exactly 1..N in strip order,
2026-08-22_desktop-create-delete-integrity.md) had create and delete but not move.
The window also predated the app-suite conventions: stock Qt controls, no health
dot, no error bar, and a refresh scheduler that silently dropped requests landing
while a read was in flight — the observed staleness.

## Solution Statement

Split by ownership, which is what makes it safe:

- **The workspaces plugin grows a manager-verb IPC surface** — it owns every label,
  order and membership mutation, and its settings.json tolerates no external
  writer. Verbs return `ok` / `busy` / `refused: <reason>` so callers report
  honestly; `ok` means dispatched, and the caller confirms against its next model
  read (a name reference can stop resolving between build and execution, and niri
  answers rc 0 either way).
- **The wslayout CLI wraps the verbs** (`desktop move`, `lane move`, `lane order`,
  `window send`, `window newlane`) so they are scriptable and testable from a
  terminal, and gains `restore --plan` (the restore preview as JSON) plus parallel
  model reads (~30ms). Free-text IPC arguments are URI-encoded at this boundary:
  the ipc transport mangles brackets and splits on spaces (measured); the plugin
  decodes with a raw fallback.
- **The window drives the verbs by drag**: workspaces reorder by grip between rows,
  lanes reorder within a workspace and move across workspaces (gaps carry the
  arrival position), window tiles drop on lanes, on a new-lane zone, or
  on workspace bodies. Suite chrome throughout; the layouts rail gains mini-map
  previews, Restore/Preview/Place-only behind confirmations, and host-mismatch
  badges.

### The verbs, and what protects them

- `moveDesktop(from, to)` — one serial batch rotates the labels between the two
  positions through the temp label `mv`, then `migrateLabels` rewrites every
  label-keyed structure. The temp is letter-initial on purpose: a numeric temp
  sorts ahead of the strip while it exists, and a lingering `0` would send
  `removeDesktop("0")`'s shift arithmetic renumbering the whole strip. The temp is
  tombstoned for the one stale-model pass, and `switching` fences the batch so
  queued Tab switches drain against post-rotation pills.
- `reorderLanes(desktop, order)` — physical `move-workspace-to-index` chain for
  the active workspace (ascending assignment to final positions), settings-only
  `laneOrder` for hidden workspaces (park order is meaningless; switch-in applies
  it). Validates set equality against a fresh model.
- `moveLane(name, desktop, position)` — bookkeeping before dispatch, the
  commitLaneRename ordering: foreignMembers, laneOrder both sides, scaffold key
  and strike list, and `lastFocused[source]` deleted (never rewritten) when it
  named the moved lane. Plugin-named lanes rename into the target's namespace;
  foreign lanes keep their name. The lane is located on ANY output and lands on
  the output its new workspace lives on. An EMPTY moved lane gets a scaffold mark —
  a deliberate drag is intent, and without the mark the culls evaporate it within
  a pass. Moving the lane the user is standing on steps focus off by name first.
- `sendWindowTo(windowId, desktop)` / `newLaneFor(windowId)` — the destination
  ladder with an active-target branch that never seeds the active workspace's
  anchor (that hides the window until a switch round-trip), and the new-lane path
  pins index resolution with `focus-monitor` before naming the spare, because an
  index reference resolves on the focused monitor.

Shared fixes the verbs exposed, applied to the existing paths too:

- **Every relabel scan covers every output.** `removeDesktop`'s rename/unname
  sweep read only the real and parking strips; a desk-named lane stranded on any
  other output (observed live: `desk:1·1` on the TV) outlived the removal and
  resurrected its workspace through `inferredLabels`. `relabelCmds(steps, scan)` is
  the one chain builder both paths use, scanning the raw lane list, tracking
  working names so a lane renamed by one step is found by a later one.
- **Cull holdoff.** For one reconcile pass after any rename batch, the two
  empty-lane culls stand down: the settle-time pass can read a model the event
  stream has not caught up with, where the old names are still visible, their
  scaffold marks have already migrated, and the cull would unset a name that by
  then belongs to an occupied renamed lane — an unnamed occupied park lane no
  pass rescues.
- **`migrateLabels` migrates label-keyed transient state** (`pendingClose`, the
  quit confirmation target, the open rename editor), and close arming is refused
  while `switching`, so a close recorded against pre-rotation numbering cannot
  close the wrong workspace.

### The window

Map-first, one surface (the style guide's own call for this app): the topography
fills the window, the layouts rail docks right so the map visibly reacts while a
layout restores. Store fixes: pending-refresh flag (requests landing mid-read are
rerun, not dropped), stringify-skip (identical model JSON never rebuilds
delegates), drag freeze (model application queues while a gesture is in flight),
a 30s watchdog into the error bar, and suite health (`niri` / `stream` /
`presets`, never a false green). Mutations are honest rather than optimistic: at
~30ms model reads, refresh confirmation beats local reordering fakery, so a drop
shows "working…" and the map lands the truth inside a second.

## Relevant Files

- `modules/features/desktop/niri/niri-desktops/plugin/Main.qml` — verbs,
  `relabelCmds`, cull holdoff, `ipcText` decode, transient-state migration.
- `modules/features/desktop/niri/workspace-layout/wslayout.sh` — verb wrappers,
  `restore --plan`, parallel `live_model`, `list --json` shape field.
- `modules/features/desktop/niri/workspace-layout/app/` — the window: suite
  chrome (`shell.qml`), Store rework, drag machinery (`DragController`,
  `DragHandle`, `DeskGap`, `DeskRow` gaps), rail (`Rail`, `PresetCard`,
  `MiniMap`), modals (`confirm`, plan preview), Docs topics.
  _Amended 2026-09-04: this directory no longer exists; the window is the Workspaces
  section of System Settings (`system-settings/app/workspaces/`), see
  `subsystems/system-settings/`._
- `subsystems/app-design/quickshell/2026-08-17_style-guide.md` — recorded
  divergence updated (the app now carries AButton/StatusDot/confirm alongside its
  map marks).

## Known limits, recorded not hidden

- The ipc transport constraint (URI-encoding at the boundary) applies to every
  free-text argument; `renameDesktop` decodes with a raw fallback so single-word
  callers keep working.
- A lane with no name yet (just created; the reconciler names occupied ones
  within a pass) cannot be dragged or dropped on — there is no stable reference.
  The window says "settling" instead of guessing by index.
- In-lane column reordering stays on niri's own keys, deliberately: this window
  moves windows BETWEEN lanes; ordering WITHIN one is visible live where it
  happens.
- The cross-output stray class is treated symptom-side (every-output scans). The
  suspected cause — `readModel`'s realName following focus onto the TV, letting
  healing passes target the wrong strip — is untouched here; pinning realName to
  the session output is the cause-side follow-up.
- The plugin-named-empty-lane scaffold-marking branch of `moveLane` is
  review-verified only (deterministically producing that state needs a relogin
  window); the foreign-empty and occupied cases are live-verified.

## Results (2026-08-22, live session, appended as verified)

Verb surface over IPC, scratch workspaces 3+ only, settings.json snapshotted first
and byte-identical afterwards (foreignMembers gained one sticky probe entry, by
design):

- Guard paths: out-of-range, same-position, non-numeric, bad JSON, no-such-lane,
  anchor-as-lane, no-such-window, bad window id — all refused with the right
  reason; `busy` returned when fired into a switch in flight, and the queued
  switch was not dropped.
- `moveDesktop` 3↔4 both directions with an occupied anchor riding; with a lane
  riding the temp chain (renamed twice, `desk:4·1 → mv·1 → desk:3·1`);
  `laneOrder`/`lastFocused` migrated keys and values.
- `moveLane` park→park occupied plugin-named (renamed, orders migrated);
  foreign empty lane real→park→real round trip (`foreignMembers` retargeted,
  survived two reconcile passes parked, arrival index appended).
- `sendWindowTo` anchor-seed onto an empty hidden workspace; active-target branch
  landed on the last-focused real-strip lane, never the anchor; repeat refused
  "already there".
- `removeDesktop` middle-of-strip through the shared chain renumbered 4→3 with
  labels contiguous after; emptied lanes culled normally once the holdoff pass
  passed.
- Transport: bracket JSON and a space-containing rename proven mangled raw and
  intact URI-encoded (`Trading Probe` round trip).
- The window: renders the live session (2 workspaces, 10 lanes, 25 windows) with
  suite chrome, health green, live indicator, proportional strips and focused
  highlights correct; `--plan` previews 18/18 placeable on a self-capture; a
  saved layout's card renders its mini-map from the `shape` field.
- `reorderLanes` on the ACTIVE workspace: physical strip reorder (first two lanes
  swapped and reverted, verified against niri idx; focus undisturbed).
- `moveLane --position 2` onto the active workspace: arrived at real-strip index 2
  exactly.
- Budget: one full model refresh is 15 execve (three parallel niri reads + jq),
  ~30ms; idle event bursts that change nothing rebuild nothing (stringify skip).

Pending a hands-on pass: the drag gestures end to end (grip → gap → verb), the
plan modal and confirmations under a pointer, and the drag-freeze behavior while
windows churn.

## Design revision, same day: the suite sidebar

A second UX pass, on request, moved the window from one scrolling map to the
suite shape — and the suite shape turned out to fit better than the map-first
argument predicted:

- **Sidebar of workspaces, one page each.** The page list is a MODEL: entries
  appear, vanish and reorder with the session (plus Layouts, and the loose page
  only while loose lanes exist). No more endless scroll; a workspace's page
  divides its height among ITS strips only.
- **Sidebar entries are drop targets.** Dropping a lane or window on an
  entry sends it to that workspace (the plugin's ladder), which is what makes
  subject-per-page navigation compatible with cross-workspace drag at all.
  Workspace reorder is the entry grips plus the gaps between entries.
- **Selection is not session state.** Clicking an entry shows the page;
  switching the session is an explicit button on the page; the gold entry dot
  marks the on-screen workspace. The shown page follows the session's active
  workspace until a page is picked by hand, and snaps back to following on the
  next external switch. In-app digits select pages and never switch the
  session.
- **The live/Refresh pair is gone.** Liveness is a footer fact ("live" /
  "polling — up to 10s behind"); Ctrl+R remains the manual override. The
  affordance language is unified: the six-dot grip means draggable, everywhere,
  with window tiles revealing theirs on hover; the repeated per-strip info dots
  collapsed to first-strip-only.

The style guide now carries all of it as binding rules: the dynamic-pages
variant in §2/§3, the drag/drop/mutation vocabulary as §14, and the
inline-component scope trap in §12. Verified by screenshot on the live session:
sidebar shape, per-workspace pages (Main and Trading, including the off-screen
chip, Switch button and washed parked strip), follow-active selection, and
keyboard page-stepping's first press; the pointer pass above still stands as
the remaining check.

## Third pass, same day: every noun carries its verbs

The gaps the second pass left, closed on request ("I'm not able to close
lanes or workspaces; I can't drag to make a new workspace; I don't understand
how to save or deploy a layout"):

- **Close, everywhere the noun appears.** Lanes get a hover ✕ (new plugin
  verb `closeWorkspace(name)`: works on any workspace and any output; occupied
  asks every window once, the emptied plugin-named lane evaporates through the
  ordinary culls, a user-named lane keeps its name and a second call removes
  the empty survivor; an already-empty one is removed outright, with the
  focus step-off when it is the standing lane). Workspace pages get Close
  workspace… over the existing gesture-grade cascade (asks, auto-switches off
  the active one, removes when empty), behind a confirm that states the
  window count.
- **Create by click or by drop.** The sidebar's "+ New workspace" row creates in
  the BACKGROUND (new plugin verb `createDesktop(kind, ref)`) — unlike the
  keybind's addDesktop, the session does not switch, because creating while
  organizing is not a request to go there. Dropping a window on the row seeds
  the new workspace with it (anchor seed); dropping a lane adopts it as
  the first lane, with the full bookkeeping migration. The window selects the
  newborn's page once the model shows it (count-guarded, so the first refresh
  cannot select the old last workspace).
- **Layouts are first-class pages.** The sidebar's LAYOUTS section lists every
  saved layout; each opens a detail page — identity, mini-map, meta, host
  chip — carrying Restore / Preview / Place only / Update from current /
  Delete, all confirmed. Every workspace page gets Save layout… (captures that
  workspace, name prefilled from its display name). Save & manage remains the
  hub with the save box and full cards. Restoring a workspace-scoped layout
  returns its lanes to the workspace NUMBER it was saved from — stated on
  the page rather than papered over.
- **Notices are sentences** ("Sent firefox to 2 - Trading", "Asked 4 windows
  on 3 - Storage to close"); the "verb: done" strings are gone. Refusals stay
  verbatim.

Verbs live-verified over IPC on scratch workspaces (create-empty with the
session staying put, window seed, lane adoption with laneOrder/
foreignMembers/lastFocused migration, empty-foreign close with bookkeeping
cleanup, teardown to baseline); the occupied-close dispatch shape is the same
close-window batch the workspace cascade already runs. The pointer pass remains
the standing hands-on check, now including the new page verbs and detail
pages.

## Fourth pass, same day: polish, and the close-out

- Button labels lost their ellipses ("Save layout", "Close workspace",
  "Save & manage") — every consequential act already confirms, so the "…" was
  the house rule restated as punctuation. "Switch to this workspace" tightened
  to "Switch here" and took the accent.
- Page actions moved out of the title's sentence: identity (name, info dot,
  on-screen chip) anchors left, the action cluster anchors right, and a long
  workspace name elides instead of pushing the buttons around.
- The sidebar found one rhythm: every row is 30px (workspace entries, nav rows,
  layout entries), the drop gaps are 8px like the page gaps, and section
  labels carry more air above than below so they bind to what follows.

Closing evidence, unprompted: between the third and fourth passes a third
workspace ("3 - Workspace") and two saved layouts ("test", "test2") appeared in
the live session — created and saved through the new verbs under a real
pointer, by the user, mid-review. The create, save and page flows work in
the hand they were built for. Still open beyond this effort: the realName
cause-side fix recorded above, and the moveLane empty-scaffold branch.

## Fifth pass: the anchored menu, and why it exists beside the drag

Asked for "a good way to move an entire lane to another workspace", then
noticed mid-pass that the grip drag already does it — which is itself the
finding: a gesture is invisible until you know it, and its author took three
passes to meet it. So the pass shipped the discoverable sibling and the
scaling pattern in one piece:

- **`Menus` + `MenuLayer`**: the app's anchored-menu primitive, owned like the
  modal stack (one open, window-clamped, Escape peels it first). Menus choose
  targets; modals gate consequences — a destructive row still confirms.
- **The lane hover cluster** becomes "Move to ▾" plus close. Move to
  lists every other workspace (the on-screen one hinted) and "+ New workspace"
  (ceiling-disabled at ten), running exactly the verbs the drag runs. Two
  inline controls is the row ceiling from here on; the next action goes in
  the menu — now a style-guide rule.

## Sixth pass: reorder everywhere the pills live, and a live bug run to ground

The manager's lane drag refused with "order does not match the workspace's
lanes". Root cause, reproduced on the live session: `desk:1·2` sat empty on the
TV — the cross-output stray class recorded above — so the model counted a lane
the strip validation could never see, and every reorder of workspace 1 was
unmatchable until the stray died. Two fixes, both in the plugin:

- **The reconciler heals desk-named strays from ANY output** (active lanes come
  home, hidden lanes park, anchors park; foreign-named lanes stay where the user
  put them — moving one's own lane to another monitor is deliberate). This
  is the symptom-side sibling of the still-open realName pin; journal-verified
  live: the stray came home and the cull removed the empty survivor within two
  passes.
- **`reorderLanes`' active branch validates by workspace MEMBERSHIP on the strip
  and tolerates members that are elsewhere** (parked mid-heal, stranded): every
  strip member must appear in the submitted order, off-strip members are
  recorded but not enforced, other workspaces' pre-heal strays are the
  reconciler's to move. The previously refused reorder now answers ok.

Reordering moved to where the pills live, per request:

- **Bar lane pills drag-reorder** (workspace-drag-reorder.patch, stacked
  after the rename patch): carry a pill, drop it on a slot, release runs the
  plugin's reorderLanes in-process — one verb under the manager's gaps, the bar,
  and the overview strip. Session-output horizontal bars only.
- **Overview workspace pills drag-reorder** (plugin strip), same manual-tracking
  mechanics: nothing reflows mid-drag (pill widths head a chain that ends at the
  layer surface), just a dim and a slot ring; release runs moveDesktop.
- **The overview close X's are gone from both pill kinds** — middle-click was
  already the close on both and is now the only close there. The overview lane
  labels deliberately do not reorder: the bar pills own that.

Recorded plainly: this pass collided with two parallel sessions in the same
file. A first commit of the plugin fixes accidentally swept the quick-switcher
rework in progress and was soft-reset before pushing; the parallel session's
next commit (70de13d, "page-order walk, map always on") then carried these
plugin fixes along with its own work, and was pushed — so the heal, the
tolerant reorder, and the overview pill changes live inside that commit rather
than under their own message. Content verified live either way. A ceiling
raise (nine workspaces to ten, Mod+0) was in flight in the same file at close
and belongs to that other session's record.
\n

## Ceiling follow-through

The ten-workspace / ten-lane ceilings (the parallel session's work; digit
rows end at Mod+0 and Mod+Alt+0) audited from the manager's side. Every mint
door already refused; two classes were still wrong:

- **`moveLane` had no target ceiling** — a move does not mint, but an eleventh
  lane on one workspace still breaks the digit row's promise at switch-in.
  It now counts the target's lanes across every output, excluding the moving
  lane, and refuses at ten. Proven live against a ten-lane fixture; the
  fixture cleaned up untouched.
- **The window still advertised elevenths after the fact.** Now the refusal
  comes before the gesture: the + New workspace row dims at ten and explains on
  click, the new-lane zone dims at ten lanes, Move to lists full workspaces
  as "full" and disabled, in-app digits gained 0 for the tenth page, and the
  workspace explanation states the rule.

## The realName pin (2026-08-23)

The last cause-side follow-up, closed: `readModel` picked the session strip by
following focus, so a click on the TV made every healing pass treat the TV as
the session strip and mint desk:* plumbing there — the faucet behind the
cross-output strays. The session display is now pinned by exact name beside
the parking and stream outputs (the house exact-name rule); focus-following
and first-real survive only as fallbacks for an unplugged display. With the
faucet closed and the reconciler's mop-up in place, the stray class is handled
at both ends. Remaining review-verified-only: moveLane's plugin-named-empty
scaffold branch.

