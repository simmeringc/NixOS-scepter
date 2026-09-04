# 2026-08-18_desktop-scaffold-restore.md: bring back the shape, not the contents

_Snapshot: 2026-08-18. Status: **LANDED, and unverified across an actual niri restart** —
the one step that cannot be exercised without logging out. Subject:
`modules/features/desktop/niri/niri-desktops/plugin/Main.qml`. This does **not** turn the
wslayout session snapshot back on; `my.desktop.niri.sessionRecovery.enable` is still
`false` and nothing here reads `session.json`._

_Amended 2026-09-04: switched off by request on 2026-09-03; see "Amendment 2026-09-03" at
the end (`my.desktop.niri.freshSession.enable`). The restore code stays and runs whenever
that option is off._

## What it does

Every niri start now rebuilds, from the plugin's own settings:

- every workspace that existed when the last session ended, with its name,
- inside each one, the lanes it was holding, in the order it was holding them,
- the workspace that was active, focused on the lane that was focused.

They come back **empty**. No window is respawned, no command is re-run, no geometry is
reapplied. What you get at login is the layout with nothing in it, which is the scaffolding
to refill.

This reverses the rule that stood from 2026-08-16 to 2026-08-18, where every session opened
with exactly one workspace on the grounds that workspaces should die with the lanes they
group. That is true of their contents and not of their shape.

## Why this and not the session snapshot

The five defects the 2026-08-16 plan verified are, every one of them, defects in restoring
window *contents*: argv erased by a shared terminal process, argv frozen at window open,
the un-normalized respawn that ratchets the loss, geometry measured on a 682px parking
output, and an autosave that destroys its own evidence. None of them touches which workspaces
existed or which lanes they held.

That shape needs no snapshot at all, because the plugin already records it as ordinary
operating state — `dynamicDesktops`, `displayNames`, `laneOrder`, `lastFocused`,
`foreignMembers` in `~/.config/noctalia/plugins/sc-niri-desktops/settings.json`, written
whenever it changes rather than every two minutes. The restore reads what was already
there. The only change to the recorded state is that it is no longer wiped at session
start.

It also means one source of truth. An external restorer (wslayout) recreating lanes would
have to reimplement the anchor names, the parking convention and the lane ordering, and
then race the plugin's reconciler for them.

## How it is built

One serial batch, in `restoreForFreshSession()`:

1. Name the real output's trailing spare `desk:<label>`, then name the spare below it for
   each of that workspace's lanes, and repeat per workspace. Naming the trailing spare makes
   niri append a fresh one an index below, which is the invariant `addDesktop` already
   rides, so consecutive names land on consecutive indices.
2. Focus the target lane **before** anything parks — parking drags focus onto the invisible
   output and niri warps the pointer on monitor-focus changes.
3. Park every anchor and every lane of every non-active workspace by name; indices renumber
   at this point, names do not.
4. Normalize the active workspace's lanes to their recorded order.

A fresh niri is distinguished from a Noctalia restart with no marker file: anchors live
permanently in the compositor, so a shell restart always finds `desk:*` names already
there and a fresh niri never does. Soft mode (parking output absent) restores the same
shape and simply does not hide it; the reconciler's stray-park pass moves everything the
moment the output arrives.

## The scaffold set, and the four culls

An empty lane is normally deleted — that is niri's own "empty lanes evaporate behind you"
behavior, and the plugin implements it by unnaming the lane and letting niri collect it.
A restored lane is empty by definition, so without an exemption the whole scaffolding would
be gone by the second workspace switch, before there was any chance to refill it.

So the restore writes a `scaffold` set (lane name → true) and four sites skip those names:

| site | what it culls |
| --- | --- |
| `reconcile`, park sweep | empty parked lanes of a non-active workspace |
| `reconcile`, real sweep | an emptied lane of the active workspace, once focus leaves it |
| `switchToIndex` | empty lanes of the workspace being left |
| `addDesktop` | the same, on the leave path |

A lane leaves the set the moment it holds a window, and from then on it evaporates like any
other. Marks for lanes that no longer exist go too, so closing a lane (`Hyper+Q`) is still
how you say you did not want it — but a *missing* lane needs **two consecutive passes** to
lose its mark (added later the same day). The pass right after the restore batch settles
can read a model the event stream has not caught up with; dropping the mark on that
snapshot hands the lane to the culls the moment it does appear, and the restore is silently
undone 150ms after it ran. One in-memory strike separates really-gone from
not-visible-yet. Only lanes the plugin named (`desk:<label>·<k>`) need the exemption; a
lane you named yourself already survived empty.

`removeDesktop` had to change with it. Its "must be empty" guard counted **lanes**, so a
workspace restored with three empty ones could no longer be removed at all, and the
middle-click close would close every window and then refuse to finish. It counts windows
now, and unnames the workspace's scaffold lanes in the same batch as the anchor — a named
lane outliving its anchor is an orphan that `inferredLabels` reads as proof the workspace
still exists, which resurrects it.

## What is still not restored

Windows. Wayland has no session-management protocol and niri exposes none, so nothing here
or anywhere else can bring one back with its contents intact. The application layer
(`2026-08-17_application-session-recovery.md`) and the work layer (`claude --resume`, git)
are unchanged and always covered more of this than the compositor did.

Respawning the programs into the scaffold (app + cwd, contents still the app's own
business) was considered and **deliberately deferred the same day**: fresh empty lanes are
the accepted starting point. If it ever comes back it needs the spawn normalization (R2 of
the 2026-08-16 plan) first, or the argv ratchet returns with it.

## The shape as recorded, 2026-08-18

A dated snapshot for the record — the live source is
`~/.config/noctalia/plugins/sc-niri-desktops/settings.json` and this section does not get
maintained. What the next login will rebuild, as of this evening:

| workspace | shown as | lanes, in order |
| --- | --- | --- |
| `1` (active memory: `desk:1·3`) | Main | SRGB, Storage, Obsidian, `desk:1·1`, `desk:1·2`, `desk:1·3` |
| `2` (active) | — | `desk:2·1`, `desk:2·2` |

`foreignMembers` routes the named lanes (SRGB, Storage, Obsidian, Monitoring, thunderbird)
home to workspace 1 whenever they reappear. This is also the first recorded answer to the
2026-08-16 plan's core complaint — "there is no authored definition of any workspace
anywhere in this repo" — with the honest caveat that it is *recorded*, not authored: the
bookkeeping wrote it down; nobody declared it.

## Interplay with wslayout

wslayout is under active development and stays untouched by this work; of its units only
the tracker (`wslayout-track`, the `Mod+Shift+T` reopen stack) runs, and the session
snapshot/restore pair stays off. One synergy fell out for free: the reopen stack records
each window's *lane name*, and reopen only places a window onto a lane that still
exists. Before the scaffold, nothing after a restart had those names, so a post-reboot
reopen landed "wherever it opened". Now the scaffold rebuilds the named lanes first, and
`Mod+Shift+T` puts the window back on the lane it was closed on.

## Verify

The restore path only runs on a real niri restart, so it cannot be exercised from a live
session. On the next one:

```sh
niri msg -j workspaces | jq -r '.[] | "\(.output) \(.idx) \(.name)"' | sort
journalctl --user -u noctalia-shell --since '2 min ago' | grep NiriDesktops
```

Expected: one `desk:<label>` per recorded workspace on the parking output, the active
workspace's lanes on the real output in their recorded order, every one of them empty, and a
single `batch:` log line containing the whole restore. The batch is logged in full
(`Logger.i("NiriDesktops", "batch: ...")`), so a partial restore is readable after the fact.
A toast ("Workspaces restored — the shape is back, empty: N workspaces, M lanes") is the
on-screen half of the verdict, in the same voice as the parking-output toasts; it is
suppressed for the trivial single-workspace-no-lanes case so it never becomes a login chime.

Before that reboot, the settings file is the prediction: whatever `laneOrder` holds is
exactly what will come back.

## Risks

1. **The index arithmetic is an assumption held across N names, not one.** `addDesktop`
   proves it for a single name. If niri ever defers appending the fresh spare, later names
   in the batch hit a lane index that does not exist yet; the chain is `;`-joined so
   it continues, the reconciler rebuilds the missing anchors on later passes, and the
   missing lanes simply do not come back. Degraded, not broken.
2. **Workspaces now accumulate across sessions.** That is the point, and it is also the thing
   the 2026-08-16 rule existed to prevent: an empty workspace made on a Tuesday is there on
   Friday again. Removing one is a middle-click on its pill.
3. **A large recorded shape means a large batch at login.** Roughly two IPC actions per
   workspace and per lane, serial. Nothing caps it.

## Amendment 2026-09-03: shape restore turned off by request

After the root reinstall the operator asked for the opposite of what this record built:
every niri start opens one workspace holding one lane, whatever the last session held.
`niri-desktops/fresh-session.nix` (option `my.desktop.niri.freshSession.enable`, on in the
host) resets the plugin's recorded workspaces and lanes just before the shell starts,
but only when niri itself is fresh: no `desk:*` workspace exists yet. A shell restart
inside a running session keeps its lanes. The restore code in Main.qml is untouched and
runs whenever the option is off.
