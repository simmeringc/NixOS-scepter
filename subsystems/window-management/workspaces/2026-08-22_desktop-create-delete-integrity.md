# Bug: workspace create/delete corrupts ordering and leaves stuck workspaces

## Metadata
- timestamp: `2026-08-22T11.05.05`
- spec_type: `bug`
- spec_number: `001`
- description: `desktop-create-delete-integrity`
- status: implemented and live-verified 2026-08-22 (results at the end of this file);
  the niri-restart half of the restore normalization is review-verified only
- subject: `modules/features/desktop/niri/niri-desktops/plugin/Main.qml`

## Bug Description

Creating and deleting workspaces in the niri-desktops plugin misbehaves in two ways.

**Ordering.** After deleting a workspace, a newly created workspace can appear in the
*middle* of the strip instead of at the end, and the number shown on every pill to the
right of the gap stops matching the key that reaches it. With workspaces 1, 2, 3: delete
2, and the strip shows pills "1" and "3", but Mod+Alt+3 does nothing while Mod+Alt+2
switches to the workspace whose pill says "3". Create a workspace now and it is labeled
"2", sorting between the survivors. Worse, which label a new workspace gets depends on a
race: `addDesktop` mints the lowest number missing from the *model snapshot*, so right
after a delete the same gesture yields "2" (fresh model) or "4" (stale model).

**Stuck workspaces.** Two independent mechanisms:

1. A workspace that owns an empty *foreign-named* lane (a lane the user named, e.g.
   "notes") can never be removed. `removeDesktop` silently refuses any workspace with an
   empty lane that is not a scaffold mark, and no sweep ever culls an empty foreign
   lane. The middle-click / quit-chord close path clears `pendingClose` *before*
   calling `removeDesktop`, so when the refusal happens the request evaporates: every
   window is closed, the pill stays, nothing retries, nothing is reported.
2. A deleted workspace can resurrect seconds later. `reconcile`'s second adoption loop
   (over `labels`, the anchors visible in the possibly stale model) does not filter
   `removalTombstones`, so a reconcile pass against a model that still shows the
   just-unset anchor writes the removed label straight back into `dynamicDesktops`;
   once the fresh model arrives the tombstone clears and the anchor-recreation loop
   rebuilds the workspace. This is the same resurrection class the tombstones were built
   against — the filter landed in `inferredLabels` but not in the adopt-from-`labels`
   loop.

## Problem Statement

The plugin has two numbering schemes that drift apart: labels are stable identities
(sorted to give strip order, painted on the pills, embedded in lane names) while
the digit chords and the IPC address workspaces *positionally*. Any delete opens a gap
between the two. Separately, `removeDesktop` has silent-refusal paths that orphan a
close request, and one adoption path ignores the removal tombstones.

## Solution Statement

Make position and label the same thing, permanently: labels are always exactly
`1..N` in strip order.

- **Renumber on delete.** `removeDesktop` unsets the anchor and every (empty) lane of
  the removed workspace, then in the same serial batch renames every numeric label above
  it down by one — anchor `desk:K` → `desk:K-1`, lanes `desk:K·j` → `desk:K-1·j`, by
  name reference so parked and real-strip lanes are equally reachable (verified:
  `niri msg action set-workspace-name --workspace <name>` accepts a name reference).
  Migrate every settings structure keyed or valued by label or lane name
  (`dynamicDesktops`, `displayNames`, `lastFocused` keys *and* values, `laneOrder`
  keys *and* values, `foreignMembers` values, `scaffold` keys, `activeDesktop`).
  Tombstone the *pre-removal maximum* label — that is the name that actually vanishes
  from the compositor; the removed label is immediately re-occupied by its renamed
  successor.
- **Append on create.** `addDesktop` mints `max(model labels minus tombstones ∪
  dynamicDesktops) + 1`, so a new workspace always lands at the end and a stale model
  can no longer pick the label. With the contiguity invariant this equals the old
  lowest-free mint in the steady state.
- **Remove the silent refusals.** `removeDesktop` refuses only *occupancy* (a window
  on a lane or on the anchor). Empty lanes — scaffold, plugin-named, or foreign —
  are unset with the anchor: the workspace is being removed and only ever with zero
  windows, so an empty user-named lane dies with it. `removeDesktop` returns a bool;
  the close flow keeps `pendingClose` armed when it returns false so the next
  reconcile pass retries (the close watchdog already retires true stalls with a
  notification).
- **Close the tombstone hole.** Filter `removalTombstones` in the adopt-from-`labels`
  loop, same as `inferredLabels` already does.
- **Normalize at session restore.** `restoreForFreshSession` relabels the recorded
  set to contiguous `1..N` while rebuilding (a fresh niri session, everything empty,
  is the one safe point), so any legacy or crash-induced gap heals at the next niri
  start instead of persisting forever.

Positional addressing (`switchTo`, `moveWindowTo`, pill text, the 10-desktop ceiling)
needs no change: with the invariant, position *is* the label.

## Steps to Reproduce

On the live session (workspaces 1, 2, 3 exist; use scratch workspaces 4+ so real ones are
untouched):

1. `noctalia-shell ipc call plugin:sc-niri-desktops addDesktop` twice → workspaces
   1..5.
2. Remove the middle scratch workspace:
   `noctalia-shell ipc call plugin:sc-niri-desktops removeDesktop 4`.
3. Observe `niri msg -j workspaces`: anchor `desk:5` survives with no `desk:4` —
   pill "5" is now reached by Mod+Alt+4, and Mod+Alt+5 is dead.
4. `addDesktop` again → the new anchor is `desk:4`, sorting *before* the surviving
   "5". Repeat steps 2–4 quickly and the minted label varies with model staleness.
5. For the stuck-workspace path: on a scratch workspace, name a lane (Hyper+R), close its
   windows, switch away (the empty foreign lane parks), then middle-click the pill:
   the workspace never leaves the strip and nothing is reported.

## Root Cause Analysis

- `addDesktop` (`Main.qml`) mints `String(n)` for the lowest `n` absent from
  `allLabels(m)` — a gap-filling mint from a race-prone snapshot. The strip renders
  labels sorted, so a gap-filling mint *inserts*.
- The IPC surface maps digits to `desktops[digit - 1]` (positional) while
  `displayLabel` paints `desk.label` and the quit prompts say "the label IS the
  number you press" — true only while labels are contiguous from 1.
- `removeDesktop` returns silently when any lane is empty-but-not-scaffold. Foreign
  lanes park even when empty by design and no cull touches them, so the refusal is
  permanent; the caller in `reconcile` has already cleared `pendingClose`, so the
  close request is dropped invisibly.
- `reconcile`'s adopt loop over `labels` lacks the tombstone filter that
  `inferredLabels` has, so a stale post-removal model re-persists the removed label
  into `dynamicDesktops`, and the recreation loop rebuilds its anchor.

## Relevant Files

- `modules/features/desktop/niri/niri-desktops/plugin/Main.qml` — all four fixes:
  `removeDesktop`, `addDesktop`, `reconcile`'s adopt loop, `restoreForFreshSession`,
  plus the header comment ("anchors are never renamed" is no longer true; the removal
  renumber renames them).
- `modules/features/desktop/niri/config.kdl` — read-only reference: digit chords are
  positional and stay so.
- `modules/features/desktop/niri/niri-desktops/plugin/BarWidget.qml` — read-only:
  routes gestures through Main.qml, no change.
- `subsystems/recovery/2026-08-18_desktop-scaffold-restore.md` — the scaffold
  semantics `removeDesktop` must keep honoring (scaffold marks migrate with the
  renamed lane names or the renumber silently unmakes a restored shape).

### New Files

- `subsystems/window-management/workspaces/2026-08-22_desktop-create-delete-integrity.md` — this
  record; results are appended after implementation.

## Step by Step Tasks

### 1. Label-migration helper
- Add a helper that, given the model and the removed label, produces (a) the rename
  commands for every numeric label above it (anchor first, then that workspace's lanes,
  ascending, so each target name is freed before it is claimed) and (b) an
  old-label→new-label map.
- Add a settings-migration function applying such a map to `dynamicDesktops`,
  `displayNames`, `lastFocused` (keys and `desk:`-shaped values), `laneOrder` (keys
  and `desk:`-shaped values), `foreignMembers` (values), `scaffold` (keys), and
  `activeDesktop`.

### 2. `removeDesktop`
- Refuse only on occupancy (lane or anchor). Unset every empty lane of the removed
  workspace, foreign and scaffold included, together with the anchor.
- Append the renumber renames to the same serial batch.
- Apply the settings migration; tombstone the pre-removal maximum numeric label.
- Return true when the batch was dispatched, false otherwise.

### 3. Close flow retry
- In `reconcile`'s `pendingClose` completion branch, clear `pendingClose` only when
  `removeDesktop` returns true; a false return leaves it armed for the next pass
  (the close watchdog remains the give-up path).

### 4. `addDesktop` mint
- Mint max+1 over the union of model labels (minus tombstoned ones) and
  `dynamicDesktops`; refuse when that exceeds 10.

### 5. Tombstone filter
- Filter `removalTombstones` in the adopt-from-`labels` loop in `reconcile`.

### 6. Restore normalization
- In `restoreForFreshSession`, build a contiguous relabel map from the sorted
  recorded labels, migrate the settings through the same function, and build the
  batch from the new labels (identity map in the normal case).

### 7. Comments
- Update the file-header model description and the affected function comments to the
  new semantics (renumber-on-delete, append-on-create, occupancy-only refusal).

### 8. Validation (live, scratch workspaces only, real workspaces 1–3 untouched)
- Restart the shell (`systemctl --user restart noctalia-shell`) to load the QML.
- Create to 5 workspaces via IPC; assert labels contiguous 1..5 in
  `niri msg -j workspaces` and in settings.
- Remove workspace 4; assert `desk:5` became `desk:4` (anchor and any lanes), settings
  keys shifted, `activeDesktop` correct, and no resurrection within 30s (three
  liveness-poll cycles).
- Delete-then-create; assert the new workspace lands at the end.
- Foreign-lane case: name a lane on a scratch workspace, empty it, park it, close the
  workspace via the pending-close path; assert the workspace leaves the strip.
- Remove a workspace *below* the active one; assert the active workspace's lanes and
  focus survive its relabel.
- Return the session to workspace 2 and the original 1–3 set; diff settings.json
  against the pre-test capture.

## Notes

- The live state was captured healthy before any change (3 workspaces, settings and
  compositor agreeing), so all corruption is transient and mechanism-driven; the
  fixes are against mechanisms, not against a wedged state.
- Renaming anchors is safe now precisely because anchors are runtime-created;
  config-declared anchors (which must never be renamed) were abolished when
  `restoreForFreshSession` landed.
- Non-numeric labels (a hand-made `desk:work`) are left out of the renumber and sort
  after the numerics; nothing mints them and none exist on this machine.
- A dropped `addDesktop` press while the runner is busy is a separate, lesser defect
  (press again and it works); deliberately out of scope here.
- The niri-restart half of the restore normalization is verified by review only in
  this pass; a live niri restart would kill every window on the session.

## Results (2026-08-22, live session)

All six changes landed in one pass; `qmllint` (qtdeclarative 6.11.1) reports no syntax
errors, the plugin loaded clean after `systemctl --user restart noctalia-shell`, and
the matrix ran over IPC against the live session using scratch workspaces 4 and 5, with
the real workspaces 1–3 untouched throughout.

- **Renumber on delete**: with workspaces 1..5 and workspace 5 active, `removeDesktop 4`
  dispatched `unset-workspace-name desk:4 | set-workspace-name desk:4 --lane
  desk:5`; anchors ended `desk:1..desk:4`, `dynamicDesktops` shifted, and
  `activeDesktop` migrated 5 → 4 while standing on the renamed workspace.
- **Top removal + resurrection soak**: removing the top workspace left `desk:1..3`;
  several minutes of journal after the final removal show no recreation batch for any
  removed anchor.
- **Foreign-lane stuck case**: a scratch workspace carrying only an empty user-named
  lane (`integrity-test-lane`, adopted into `foreignMembers`) was removed cleanly via
  the close path — the batch `unset-workspace-name desk:4 | unset-workspace-name
  integrity-test-lane` ran, and the `foreignMembers` entry was cleaned. Under the old
  code this workspace was silently unremovable forever.
- **Settings integrity**: post-test `settings.json` diffed identical to the pre-test
  capture except `lastFocused["1"]` (natural drift; workspaces were also being switched
  at the keyboard mid-test).

One test-procedure casualty, not a plugin defect: a window-id lookup by app id picked
a live terminal on workspace 2 (a Claude session titled "What's up") instead of the
freshly spawned test window, and closed it. It was restored through `wslayout undo`
(a fresh shell at the recorded cwd; the session itself is `claude --resume`-able), at
the cost of one stale ghostty entry now sitting on the reopen stack. Rule for next
time: when a live test must close a window, record the spawned window's id from the
model delta at spawn time and act only on that id.
