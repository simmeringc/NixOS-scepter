# Feature: every online display carries its own workspace set

## Metadata
- timestamp: `2026-08-23T07.45.00`
- spec_type: `feature`
- spec_number: `005`
- description: `per-display-workspace-sets`
- status: implemented 2026-08-23 across P1-P10 (commit per phase, e96ecce..d7f3c19)
  and LIVE the same morning once the session unlocked (ca06e94 carries the two
  switch-on fixes): the engine deployed clean, DP-2's set bootstrapped itself (anchor
  minted, its occupied lane absorbed in place, invisible to the stream viewer), and
  the scratch verb matrix on DP-2 — createDesktopOn, qualified rename, moveDesktop
  rotation with full record migration, removeDesktop renumber — ran green over IPC
  with the primary set byte-identical and zero runner pauses. Still owed: the
  retirement/restore round-trip (needs a stream gap) and the user's hands-on pass over
  the overview rows, recovery drags, per-display chords and manager. Amended
  2026-09-04: the CLI rebuild that was owed has happened (the installed `wslayout`
  carries `cmd_recover`), and the fresh-niri multi-set restore is moot while
  `my.desktop.niri.freshSession.enable` is on (`fresh-session.nix` empties the record
  before the shell starts, so a fresh niri never restores a set).
- subject: `modules/features/desktop/niri/niri-desktops/` (engine, bar widget,
  launcher provider), `workspace-layout/` (CLI, manager app, bar capsule)

## Problem Statement

The workspace system managed ONE set of workspaces, pinned to the session display;
the stream plug was ignored by the healing machinery and a vanished monitor's lanes
landed on the lost-monitor shelf as anonymous lane groups. The user wants every
online real display to carry its own isolated set with all of today's functionality:
its own overview row, switching, quick switcher, recovery, manager, CLI.

## Decisions (settled with the user)

- Any online real display gets a set; the primary is always row 1. The stream plug
  counts as online while a Moonlight session is active (streamParked false).
- Mod+Alt chords and lane chords act on the set of the display holding the keyboard
  (the quick switcher's per-screen rule). Clicking another row's pill in the
  overview switches that set AND takes the keyboard there.
- A display offline past a ~60s grace window retires its set to the RECOVERY AREA:
  grouped by device, workspaces listed BY NAME, restored manually (click when the
  device is back, or drag into any live row). A zero-window set never retires — it
  stays live-parked and reattaches on reconnect, so stream blips are seamless.
- Pills stay in index mode everywhere: "3 - Trading" named, "1 - Workspace"
  unnamed (the "Workspace N" whole-name experiment shipped for one morning and was
  reverted on request the same day — the index always leads). Prose naming a
  non-primary workspace qualifies with the device.

## Architecture

- **Naming codec** (`parseDesk`/`composeDesk`, mirrored in wslayout's jq): the
  frozen `desk:` prefix and `·` laneSep gain two separators inside the label field —
  `desk:2@DP-2·3` is lane 3 of DP-2's workspace 2, `desk:2@DP-2~1·3` the same lane
  retired to recovery generation 1. Absent `@` = the primary set, whose names and
  top-level settings are UNTOUCHED (zero migration of live state). `~gen` exists
  because niri rejects duplicate names: a returned display mints a fresh set while
  recovery still holds the old one.
- **Addressing**: QML IPC functions have fixed arity, so verbs keep their names and
  signatures and the display rides inside the desktop argument as a qualified label
  ("2", "2@DP-2"; the primary connector aliases to bare). Keybind verbs resolve
  bare positions on the FOCUSED display; manager verbs keep the primary default.
  New verbs only where no argument could carry the set: `createDesktopOn`,
  `restoreSet`, `recoverWorkspace`, probes `desktopRows`/`recoveryState`.
- **Settings**: top-level keys stay primary-only; `displays.<connector>` holds each
  other set's records, `recovery.<connector~gen>` the retired ones. `scaffold`,
  `lostFrom`, `monitorNames` stay global (lane names are globally unique);
  `foreignMembers` is per-set with `fmLookup` answering ownership across maps.
- **Reconciler**: N managed strips share the one parking output. New passes:
  bootstrap (seed a fresh display's record, mint `desk:1@key` on its own spare, then
  the absorb pass adopts its raw occupied lanes in place — renames only, invisible
  to a Moonlight viewer) and offline retirement (two-strike + grace; renames lanes
  into `~gen` and parks them, unsets anchors — the record is the structure — and
  applies the settings move only after the batch dispatches). Stray routing, unpark,
  both culls, anchor recreation, absorb and all recording run per set through one
  `deskSet(key)` context, primary behavior byte-identical as the k="" case. Index
  references resolve on the focused monitor, so cross-display mints bracket focus.
- **Surfaces**: the overview stacks one pill row per online set (device titles only
  at ≥2 rows; single-display layout pixel-identical), recovery area beneath as
  device groups of NAMED workspace entries with click/drag restore; the `lost:`
  shelf remains for unowned evacuees. The bar capsule shows its own screen's set;
  the quick switcher walks the focused display's full strip; launcher rows carry a
  place suffix. The manager sections its sidebar by display with per-set ceilings
  and a RecoveryPage; the CLI model adds `sets[]`/`recovery[]`/`focusedSet` (top
  level still means the primary set), `--display` flags, and `wslayout recover`.

## config.kdl: zero diff, deliberately

The lane chords (Mod+1..0, Hyper+N/R/Q, Page_Up/Down, wheels) are native niri
actions and niri workspaces are strictly per-output — already per-set by
construction. The Mod+Alt chords spawn IPC verbs whose bare positions now resolve
against the focused display inside the plugin, so the same binds act per-set with
no config change. No new bind is warranted: focus moves between displays by pointer
or monitor binds, and every chord then acts there.

## Known limits, recorded not hidden

- Layout capture (`wslayout capture --desktop`, the manager's Save layout) stays
  primary-scoped; a secondary set's shape survives through retirement/recovery
  instead. Extending capture with `--display` is the natural follow-up.
- Dragging a recovery ENTRY onto a live workspace pill merges its lanes
  (recoverLanes) without trimming the recovery record's entry; the emptied entry
  shows zero windows until the whole record retires through the hygiene cull.
  Entry-click and drop-on-+ use recoverWorkspace, which does trim.
- The lost-shelf pill's drop-on-+ still mints in the primary set only
  (recoverGroupToNew has no display argument); another row's + explains and
  refuses. Shelf drops on any row's PILLS work across sets.
- Cross-display workspace MOVES (a whole workspace to another display outside
  recovery) were deliberately not a gesture anywhere; lane moves and the recovery
  verbs covered the intent. Amended 2026-09-01: `moveDesktopTo` (plugin verb, IPC
  only — wslayout carries no wrapper) is `recoverWorkspace`'s live-to-live twin
  plus `removeDesktop`'s source renumber, in one batch: member lanes rename into
  the target namespace where they sit (a hidden workspace's parked lanes never
  move), the anchor unsets, the target's anchor is the reconciler's to mint, and
  the source strip renumbers to 1..N. It lands at the END of the target strip for
  recoverWorkspace's stated reason. Gestures: the overview strip's pill drag now
  crosses rows (the foreign row's + pill is the drop), the manager takes a
  workspace grip on another section's gaps and its + New workspace row, and the
  workspace page carries the drag's menu twin ("Move to display"). Amended
  2026-09-01 later the same day, on the report that the on-screen refusal was the
  first thing hit: the ACTIVE workspace now moves too, in two acts — the verb
  arms `pendingMove`, switches to the neighbour (the close sweep's rule and
  choice), and the reconcile pass completes the move once the lanes are parked,
  `pendingClose`'s exact shape with a 10s watchdog as the give-up path. Arming is
  the LAST guard on purpose: it switches the user's screen, so every refusal
  knowable up front fires first. Known wrinkle: initiating it from a display that
  does not hold the keyboard pins focus to the source display (switchToIndex's
  own rule), and nothing brings it back.
- Accepted risks of the move, from the 2026-09-01 clear-eyes pass, recorded not
  hidden. (1) Drops address by POSITION captured at drag start; the manager
  freezes its own view during a drag but the plugin can renumber underneath
  (a chord close, another session), and the drop then moves whatever now holds
  that position — the reorder drag has always had the same exposure. (2) The
  two-act move validates before arming, but the completion re-validates half a
  second later; if the target filled or a close armed in that window, the screen
  has already switched when the refusal toasts. (3) Chording back to the armed
  workspace mid-flow gets switched away again each pass until the 10s watchdog
  gives up — pendingClose behaves identically.
- Position was two different numbers, found by the second clear-eyes pass the
  same day. The wslayout model computed `position` from the raw index in the
  `dynamicDesktops` array and listed workspaces in that order, while the plugin
  resolves a position against label-sorted pills. The array is not promised
  sorted: `migrateLabels` mapped it in place, so one in-row rotation left
  `[1,3,2]` on DP-2, and from then on every position-addressed manager verb on
  that set (switch, close, rename, reorder, and the cross-display move) hit the
  neighbour. Fixed on both sides: `migrateLabels` re-sorts after the map so the
  record stays canonical, and the model sorts numerically before indexing and
  before building each set's list (which also fixes `unique`'s string order
  putting "10" before "2"). Verified by rendering a deliberately reversed
  settings copy through `wslayout show --json`: positions and list order follow
  labels. Workspace ENTRIES in the sidebar now take a workspace grip from
  another display's section too, the same end-landing move the gaps and the +
  row make, and a same-set grip no longer lights an entry it would do nothing
  on.
- Dropping a recovery entry on a row's PILL used to merge its lanes into that
  workspace (`recoverLanes`), which threw away the entry's name, index and shape
  and left the record untrimmed. Amended 2026-08-23 evening: every drop on a row
  now lifts the whole workspace through `recoverWorkspace`, landing it at the END
  of that row — the row's own grip drag is the second gesture that puts it at an
  index, so no renumbering happens inside the lift and the batch stays single.
  The merge path survives only where it belongs, on the `lost:` shelf.
- The overview lane-label overlay stays primary-gated (the niri-overview-math
  transcription is deliberately untouched).
- wslayout.sh now carries the primary connector literally ("DP-3" in `sets[0]`)
  beside its existing "DP-1" — the same files-that-cannot-read-nix list the
  `my.desktop.niri.parkingOutput` description keeps.
- The `offlineSinceMs` clock is in-memory: a shell restart restarts the grace
  window, which only ever delays a retirement.
- Amended 2026-08-23 evening, the hole between offline and retired. A display
  leaving `managedKeys` dropped its set from every surface INSTANTLY while
  retirement waited out the 60s grace and a second offline pass, so in between
  the workspace was nowhere — no row, no recovery entry, nothing to click or
  drag. Reported from a real Moonlight quit: "that lane disappears completely".
  Two fixes, both in the plugin. The recovery area now lists PENDING groups —
  a live `displays.<key>` record whose display is absent — beside the retired
  ones, same shape, same drag, so the set is reachable from the first offline
  pass and the entry does not change when the retirement behind it lands. And
  nothing used to SCHEDULE the deciding pass (parking the plug moves no lane, so
  no workspace event fires, and the 10s poll emits nothing on an unchanged
  model), so a display could go offline in front of an idle desktop and never
  retire at all: an `offlineWakeTimer` now fires at grace+1s, and the first
  strike schedules the second pass itself.
- Lifting a pending workspace also unsets its ANCHOR, which only a pending source
  still has (retirement unsets anchors as it goes). A desk-named lane left behind
  after its record is gone resurrects the workspace as a phantom through
  `inferredLabels`, on a display that is not even connected.
- An emptied source record is DELETED, pending or retired, and that deletion is
  what makes "reconnect and it starts fresh" true: bootstrap seeds a display with
  no record, so a plug returning after its last workspace was dragged away mints
  a clean set instead of resurrecting an empty husk.
- `wslayout show`'s recovery section is built by its own jq from
  `settings.recovery`, so it lists RETIRED records only; `wslayout recover list`
  reads `recoveryState` from the plugin and sees pending groups too. The manager's
  sidebar has always listed offline sets (the CLI model builds `sets[]` from the
  records, not from `managedKeys`) but does not yet mark them offline. Amended
  2026-09-01: the model now carries `sets[].online`, a best-effort desktopRows
  probe folded into `wslayout show --json` that defaults every set to online when
  the shell is not answering, and the workspace page's Move to display menu
  disables offline targets with an "offline" hint. The sidebar sections
  themselves still do not mark offline.

## Verification

Per house rule, passive checks by the agent, hands-on by the user.

- P1-P3 live-verified: capsule parse against the old 6-field line; codec/model
  refactors deployed with the workspace model byte-identical across the restart and
  `desktopRows` reporting the primary row (1 Main / 2 Trading / 3 Media)
  plus DP-2 managed-online with an empty set awaiting bootstrap.
- The set-workspace-name "failures" during verification were the session LOCK: a
  locked niri answers rc 0 and drops actions (queries still served). Worth keeping:
  verify actions by state readback, never rc — and check `loginctl show-session 3
  -p LockedHint` before concluding anything about action delivery.
- P9 CLI verified against the live session from the working tree: model JSON
  (sets/recovery/focusedSet/stats), tree render, 8-field barstate, flag parsing.
- Deferred to the unlocked session, in order: shell restart → journal clean →
  DP-2 bootstrap observed in `niri msg -j workspaces` (desk:1@DP-2 parked, raw
  lanes absorbed in place) → `desktopRows` two rows → per-set switch/create/close
  over IPC → retirement/restore exercised with the Sunshine prep's own slide
  commands (`niri msg output DP-2 position set 20000 22000` / `-- -1728 161`),
  only between Moonlight sessions → rebuild for the CLI → `wslayout gui` browse.
  The fresh-session multi-set restore rides the next deliberate niri restart.
- `moveDesktopTo` verified by readback with scratch workspaces, both directions
  of complexity: an empty top-label move (anchor unset alone, target anchor
  minted by the reconciler as `desk:4@DP-2`) and a mid-strip move that renumbered
  the source in the same batch (`unset desk:4 | set desk:4 --workspace desk:5`,
  journal clean of rejects). Refusals answered as written for same-display and
  on-screen sources; `settings.json` matched the live rows after cleanup. Not
  exercised live: a move carrying occupied lanes — that loop is
  `recoverWorkspace`'s member walk verbatim; the pointer gestures are the user's
  hands-on.
- The two-act ACTIVE move (2026-09-01): guards-before-arm verified live (a bad
  target and a same-display call on the on-screen workspace both refused with no
  switch dispatched), and the non-active path re-verified through the
  restructured entry after the shell reload. The arm-switch-complete sequence
  itself switches a visible screen, so per house rule it was not fired by the
  agent; the failure surface is the "Move did not land" toast (hard refusals
  verbatim, watchdog at 10s).
