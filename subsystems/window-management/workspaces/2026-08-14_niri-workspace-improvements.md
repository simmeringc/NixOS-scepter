# 2026-08-14_niri-workspace-improvements.md: making lanes deliberate

_Snapshot: 2026-08-14. Status: item 1 REJECTED 2026-08-24, item 2 still PLANNED with no
code. Both items follow hide-spare-lane (`8385d62`), which stopped every surface drawing
niri's trailing spare lane. That change made the spare invisible; it did not make it
unreachable, and it did not give Hyper+N anything new to create. This is the rest of that
thought. Subject: `modules/features/desktop/niri/hide-spare-lane/`, the lane binds in
`modules/features/desktop/niri/config.kdl`, and `niri-desktops/plugin/Main.qml`._

**Item 1 is not wanted. Do not build it.** Walking down into the spare is the wanted
gesture, not the bug: go down off the last lane and the next one appears, go back up and
it is gone, and that step IS how you say you want another lane. Decided 2026-08-24 with
the same pass that turned hide-spare-lane back on and made the spare leave on the frame
you leave it (the lingering copy, not the walk, was what got the feature reverted for a
day). Item 1's own premise — "you land on a blank lane with no pill" — was never true:
standing on the spare is exactly what brings its thumbnail and its pill back. Item 2 is
untouched by this and still reads correctly.

## Where it stands

niri keeps exactly one empty unnamed lane at the bottom of every output. It is an
invariant, not a lane you made. hide-spare-lane stopped the overview, the bar pills and
the plugin's lane labels from drawing it, so you now see exactly the lanes you made.

Two things that leaves unfinished, both reported from use:

1. **You can still walk into it.** Mod+Page_Down steps onto a lane that nothing on
   screen says is there. You land on a blank lane with no pill, which is worse than the
   blank pill was, because now there is no warning.
2. **Hyper+N can only ever reach the one.** It focuses the spare. Press it again and you
   are already there, so nothing happens. There is no way to lay out four empty lanes and
   then fill them, which is the actual want: prepare the lanes, then work.

What reaches the spare today:

| path | bind | today | wanted |
| --- | --- | --- | --- |
| relative walk down | `Mod+Page_Down` | lands on it | stop at the last real lane |
| wheel walk down | `Mod+WheelScrollDown` | lands on it | stop at the last real lane |
| by index | `Mod+1..9` | lands on it | leave it, see Decisions |
| new lane | `Hyper+N` | lands on it | lands on it, and mints the next |
| push a window down | `Mod+Shift+Page_Down` | lands on it | leave it, that is how you make a lane with something in it |
| overview click | pointer | already blocked by hide-spare-lane | unchanged |
| overview drag | pointer | lands on it via `NewAt(last + 1)` | unchanged |

## 1. Stop the relative walk at the last real lane

`Monitor::switch_workspace_down` clamps the step to `self.workspaces.len() - 1`, which is
the spare. The fix is the clamp, not the bind: move the ceiling to the last lane that
is actually drawn. `Mod+WheelScrollDown` runs the same action and is fixed for free.

This belongs in `hide-spare-lane/niri-hide-spare-lane.patch`, not a new module. It is the
same rule the render filter already applies, extended from "what is drawn" to "what is
reachable by walking", and splitting them across two patches would let them drift.

**The trap, and it is the whole reason this needs writing down: do not clamp
`switch_workspace(idx)`.** The plugin's `newLane()` reaches the spare by dispatching
`focus-workspace <idx>` against the spare's index, which is exactly that function.
Clamping it would break the one bind whose entire job is to go there, and the failure
would look like "Hyper+N stopped working" with nothing pointing back here. Only the
relative step gets the new ceiling.

Two more details worth getting right the first time:

- **Already on the spare must be a no-op, not a step backwards.** The naive clamp
  (`min(active + 1, spare - 1)`) moves you UP when you are standing on the spare, which is
  the state Hyper+N puts you in. The ceiling has to be floored at the current index.
- **Leave `move_column_to_workspace_down` alone.** It carries its own clamp to
  `len - 1` in a separate function, so patching the focus path does not touch it. That is
  correct and deliberate: pushing a window down onto the spare is a deliberate act that
  creates a lane with something already in it, which is the whole point of the spare
  existing.

Implementation shape: `hidden_spare_idx()` splits in two. A plain `spare_idx()` answering
"is the last lane the spare" (unnamed, no windows), and the existing render guards
(not active, no switch over it) layered on top for the draw path. Navigation uses the
plain one, because whether you can walk into it should not depend on whether an animation
happens to be running.

## 2. Hyper+N mints a lane per press

Today `newLane()` focuses the spare and stops. Making each press produce a distinct lane
means the one you just landed on has to stop being the spare, so that niri mints a new one
below it.

niri's test for a lane worth keeping is `has_windows_or_name()`. A prepared lane has
no windows by definition, so it has to get a name. The plugin already does this for
occupied lanes: `freshLaneName()` mints `desk:<label>·<k>` from the names that actually
exist across both outputs plus its own in-flight allocations, so it cannot collide. So the
mechanism is one extra command in `newLane()`: focus the spare, then name it. niri keeps
the named lane and spawns a fresh spare underneath, and the next press repeats.

**What fights it.** The reconciler culls emptied lanes of the active workspace:

```js
if (laneLabel(rl.name) === active && !rl.isOccupied && !rl.isActive)
  fixes.push(["unset-workspace-name", rl.name]);
```

Unnaming hands the lane back to niri, which garbage-collects it. That rule is load
bearing and should stay: it is what stops lanes you emptied and walked away from piling
up. But it is exactly the rule that makes prepared lanes impossible, because the moment
you Hyper+N off a prepared lane it is named, empty and no longer active, so it evaporates
behind you. You would never accumulate more than one.

**The discriminator is intent, so it has to be recorded.** A lane you emptied and left
should go. A lane you deliberately made and have not used yet should stay. Nothing about
the lane's own state tells those apart, so the plugin has to remember: a
`preparedLanes` key in plugin settings, alongside the `lastFocused` / `foreignMembers` /
`laneOrder` keys already there, holding the names of lanes minted by Hyper+N. The cull
skips a lane while its name is in that set. The name comes out of the set the first time
the lane holds a window, and from then on the lane is ordinary and the normal cull applies.

That is the whole design. One settings key, one exemption in the cull, one extra command
in `newLane()`.

**It composes with hide-spare-lane for free**, which is worth checking rather than
assuming. A prepared lane is named, so the compositor filter, the bar filter and the lane
label all keep it (all three test unnamed AND unoccupied). Its pill shows the bare index,
because `laneDisplayName()` returns "" for `desk:*` plumbing names. So four prepared lanes
read as pills 5, 6, 7, 8 with the spare still hidden below them, which is exactly right:
the lanes you made are visible, the one you did not is not.

## Risks

- **Mashing the key.** Each press is a separate `noctalia-shell ipc call` spawn, measured
  at 22-27ms plus ~30ms in the plugin (`../rendering/2026-08-10_niri-desktop-performance.md`). Two presses
  inside that window both read the same model and both target the same spare index, so the
  second renames the lane the first just made instead of making another. `pendingNames`
  guards the name from colliding but not the target. Needs the same settle or serial guard
  the workspace switch already carries. `repeat=false` is already on the bind, so holding the
  key is not the problem; fast repeated presses are.
- **Prepared lanes surviving a workspace switch.** Parking renames lanes to `desk:<label>·k`,
  which is the shape prepared lanes already have, so they should park and unpark like any
  other. Unverified. Check before building, because an empty lane that vanishes across a
  switch is worse than not having the feature.
- **Prepared lanes surviving a niri restart.** Lanes do not persist across a restart;
  the plugin recreates anchors from settings. Prepared lanes would need the same treatment
  or they quietly disappear on logout. Decide whether that is worth it (see Decisions).

## Decisions

- **`Mod+1..9` keeps reaching the spare by index. Recommend leaving it.** Naming an index
  is explicit in a way that walking is not, and it is the same door Hyper+N uses. The
  counter-argument is that with the spare hidden there are fewer pills than numbers, so
  `Mod+5` against four lanes is more likely an off-by-one than an intention. Not worth a
  patch either way until it actually annoys.
- **Should `Mod+Page_Up` stop above the first lane?** No. `empty-workspace-above-first`
  is off and this config never sets it, so there is no top spare to walk into. Nothing to do.
- **Should prepared lanes survive a niri restart?** Recommend no, at least at first. They
  are scaffolding for a work session, not furniture, and recreating empty named lanes
  at login is the kind of thing that goes wrong quietly and leaves you with a strip of
  ghosts. Revisit if it turns out you prepare the same shape every day, at which point the
  right answer is a saved layout in `workspace-layout/`, not resurrection.

## Order

Item 1 first. It is a handful of lines in a patch that already exists, it fixes a live
annoyance on its own, and it does not depend on anything in item 2. Item 2 is the larger
piece and touches the reconciler, which is the most delicate code in the plugin.
