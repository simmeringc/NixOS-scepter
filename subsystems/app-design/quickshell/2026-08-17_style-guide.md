# 2026-08-17_style-guide.md: Quickshell app design

How the homegrown desktop applications in this repo are built. Dated by when it was first
written, like everything under `subsystems/`, and edited in place to stay binding on all
the applications it names.

**Named for Quickshell rather than for QML or Qt, deliberately.** Roughly half of what
follows is Quickshell's behavior and not the language's: `ShellRoot` and `FloatingWindow`
(§2), singletons registering without a `qmldir` (§3), `Process` and `StdioCollector` (§8),
`execDetached` (§9), the packaging in §13, and several of the traps in §12. Someone
who reads those as QML problems will search Qt's documentation and find nothing, because
Qt does not have them. What would survive a rewrite in another toolkit is the architecture
— §1, §6, §7, §11, and the scale in §4. Everything else here is this stack's.

There is one application: **System Settings**
(`modules/features/desktop/system-settings/app/`), the 2026-08-29 consolidation of what
were five separate windows (`subsystems/system-settings/2026-08-29_consolidation-plan.md`).
Its sections keep the old programs' names and boundaries — Security, Storage, NixOS,
Devices, Workspaces — and each section remains a face over its own CLI, which kept its
own feature module and its own process model. The window is one process; the brains
stayed five.

The boundaries between the first three sections are worth stating, because each was drawn
against the one before it: **Security owns change that has not happened yet.** **NixOS owns
what the system currently is.** **Storage owns the hardware the system is stored on.**
A generation is a fact about the past and belongs to the second; an update candidate belongs
to the first; a SMART counter belongs to the third.

## 1. The one rule everything else follows

**The CLI is the brain. The GUI is a face.**

Every fact an application displays is a read of `<tool> <subcommand> --json`. Every action
one takes spawns the same command a terminal user would type. The QML never computes
policy, never shells out to a pipeline of its own invention, and never enforces a gate.
Gates live in the CLI, which asks again in its own terminal.

This is not architectural purity. It buys three specific things:

- The tool works over SSH with no display, which is when you most need it.
- The GUI cannot develop behavior the CLI lacks, so there is one thing to test.
- An application that dies loses nothing. State lives in the system, not in the window.

The corollary is that **a new surface starts as a CLI subcommand emitting JSON**, and the
page is written against that JSON afterward. Never the other way around.

## 2. Application shape

One `FloatingWindow`. Navigation on the left, content on the right, modal layer above
both. At System Settings' scale (five sections, forty-odd pages) the navigation is
THREE panes: a slim icon rail of sections (drawn glyphs, attention dots from the
rollup), then a page column for the selected section headed by search, then content.
One flat list of every page was tried first and failed the way macOS Ventura's did —
a linear phone pattern in a landscape window. A future app small enough for a single
sidebar of pages may still use one; the rail earns its 64px only past a handful of
sections.

**Unless there is only one surface.** A sidebar listing one page is furniture: an
application with a single live surface drops the sidebar, the `Loader` and `Nav`, and
takes only §3 onward. No current application is in that state, but the rule stands for
the next one that is.

**And pages may be a model, not a roster.** Workspace Layout's sidebar lists one entry
per *workspace* — entries appear, vanish and reorder as the session changes — plus its
fixed pages (Layouts, and the loose-lanes page only while any exist). The shape is
this section's shape; only the page list is data. What that costs and buys is §14's
subject, including the rule that made it work: sidebar entries are themselves drop
targets, so cross-page drags never require the destination page to be open.

```
ShellRoot
└── FloatingWindow                      title, implicitWidth/Height, minimumSize
    ├── Item (focus: true)              keyboard owner, fills the window
    │   └── Row
    │       ├── Rectangle  sidebar      brand, page list, liveness footer
    │       └── Rectangle  content      error bar + Loader for the current page
    └── ModalLayer                      anchored over everything
```

The sidebar is `Theme.bgDeep`, the content area is `Theme.bg` with `topLeftRadius:
Theme.radius`. That single rounded corner is the whole visual join between the two panes.
Sidebar width 210.

Pages are declared as a list of `{key, label}` on the window and loaded by filename
convention: key `overview` loads `OverviewPage.qml`. A `Loader` whose `source` is derived
from `Nav.current`, with an `onStatusChanged` that surfaces a load failure into the error
bar rather than showing an empty pane.

**Every page is a `Flickable`** with `clip: true`, `boundsBehavior: Flickable.StopAtBounds`
and `contentHeight: col.implicitHeight + Theme.pad`. Content that fits does not scroll;
content that does not fit never gets clipped invisibly.

**The one exception: a page whose content is a single long list is a `ListView`.** A
`Repeater` instantiates every delegate, so a few hundred rows means a few hundred live QML
objects with their own bindings before the window can paint. `ListView` keeps only what is
visible. NixOS Manager's generations page has 333 rows and is the reason this rule exists.
Lay such a page out with anchors, header on top and the `ListView` filling the rest, rather
than nesting a scrolling view inside a scrolling view.

**Per-row actions appear on hover, not on every row.** Three buttons times three hundred
rows is not a table, it is a wall.

## 3. Singletons

Four, always the same four, one file each with `pragma Singleton`:

| Singleton | Owns |
| --- | --- |
| `Theme` | Design tokens. Nothing else. |
| `Nav` | Which page is current. One string property. |
| `Store` | All data and all actions. The only thing that spawns a process. |
| `Modals` | The modal stack. |
| `Docs` | Every explanation string in the app. |

That is five, and the count is not the point. The point is that **pages hold layout and
nothing else**. A page that computes a value inline is fine; a page that spawns a process is
a bug.

A single-surface application drops `Nav`, because there is nothing to navigate between.
With dynamic pages, `Nav.current` holds a KEY (`"desktop:3"`, `"layouts"`), not a
filename; the shell resolves keys to pages, and validity is re-checked on every model
refresh (a page whose subject vanished falls back to a page that exists).

Quickshell registers singletons in the config directory automatically. Import them with
`import qs`. There is no `qmldir`.

## 4. Tokens

`Theme.qml` reads Noctalia's live scheme from `~/.config/noctalia/colors.json`, the same
Material token file the bar renders from, so an application matches the desktop including
scheme
changes. Every token has a Gunmetal fallback so the window is never unstyled. Re-read on a
60 second timer, because schemes change rarely and a minute of lag on a recolor is
invisible.

```
bg       mSurface          content pane
bgDeep   mShadow           sidebar, window background
card     mSurfaceVariant   every Card
text     mOnSurface        primary type
subtext  mOnSurfaceVariant labels, secondary type
outline  mOutline          every border
accent   mPrimary          selection, primary action
onAccent mOnPrimary        type on an accent fill
error    mError            failures, danger actions
```

Derived, not from Noctalia:

- `cardHi` = `Qt.lighter(card, 1.18)`. Hover.
- `selection` = accent at 0.16 alpha. The current sidebar item.
- `disabledText` / `disabledFill`. **A disabled control keeps a legible label and a visible
  fill.** Dimming by opacity alone made buttons read as rendering artefacts rather than as
  controls that are currently unavailable.

Health colors are chosen, not tokens: `good #6fbf73`, `warn #e0a63c`, `off #6a777d`. Red
comes from `Theme.error` so it tracks the scheme.

Scale, and there is no other scale:

```
pad 14   padS 8   radius 10
fontS 11   fontM 13   fontL 16   fontXL 20
measure 760        cards stop growing here
labelWidth 172     the label column in a key/value row
```

`measure` is load-bearing. A key/value row stretched across a 1900px window puts the label
and its value a hand's width apart, which reads as broken tab spacing rather than as a pair.
Cards constrain their content to `measure` by default and opt out with `constrain: false`
for tables and event lists that genuinely want the width.

## 5. The component vocabulary

One copy of each lives at the root of System Settings' `app/` and every section imports
it (§11). The Workspaces section draws a spatial map instead of listing facts: `LaneMap`,
`WinTile` and the drag machinery of §14 (`DragHandle`, `DragController`, drop gaps,
sidebar entries as drop targets) where the other sections have `Card` and `KVRow`; its
sidebar entries are a model (one per workspace) and the modal stack's `plan` kind (the
restore preview) exists for it. That is recorded divergence, not drift.

The consolidated `Theme` is the union the five copies had grown: `bytes` with the TB
branch, `ago`, `duration`, `temp`, `pctColor`, `parked`. **This vocabulary is for a
surface that lists facts.** One that draws a picture takes the tokens, the health
semantics and the info affordance, and invents its own marks.

- **`Card`** — a titled group. Optional health dot, optional info dot. `default property
  alias` so children nest naturally. Constrains to `measure` unless told not to.
- **`KVRow`** — one fact. Label left in `subtext` at `labelWidth`, value beside it in
  `text`. Options for `mono` and `wrap`. The value sits *next to* its label, not pushed to
  the far edge.
- **`AButton`** — an action. Variants `accent` (primary), `danger` (destructive), plain.
  `enabled_` and `disabledReason`: clicking a disabled button opens a modal explaining why
  rather than doing nothing silently.
- **`StatusDot`** — 9px, `ok`/`warn`/`bad`/`off`.
- **`InfoDot`** — a circled i that opens `Docs.topics[topic]`. The glyph is **drawn from two
  rectangles, not typeset**. A text "i" centered in a 13px circle lands wherever the font's
  metrics put it, which is never the optical center. It is invisible when the topic does not
  exist, so a page can name a topic before the copy is written.

Naming: property `state_` and `enabled_` carry trailing underscores because `state` and
`enabled` are taken by `QtQuick.Item`. Keep the underscore rather than inventing a synonym.

## 6. Health

Four states, and the grading is deliberately conservative.

- **ok** — the surface is doing its job.
- **warn** — the posture is not final, or a signal is degraded. Wants a decision eventually.
- **bad** — something is failing right now.
- **off** — no data yet, or the feature is scaffolded off.

**Never a false green.** A surface with no data is `off`, not `ok`. This is the rule that
makes the dots worth looking at: green has to mean something was actually checked.

`Store.health(key)` grades one surface. `Store.worst()` rolls the whole app up into the dot
beside the wordmark. A green wordmark dot means the window can be closed.

## 7. Copy

Meaning lives in `Docs.qml`, one map of `topic -> {title, body}`. Pages carry a topic key,
never a sentence. This keeps wording consistent across pages and puts the reasoning from the
plan documents inside the tool instead of only in `subsystems/`.

Bodies are **plain prose, not markdown**. Blank lines separate paragraphs. Write them the
way you would explain it out loud, including the trade-off and the reason. An explanation
that only restates the label is worse than no explanation.

**A parenthetical in a title names the program or unit doing the work.** "Firmware (fwupd)"
yes. "Firmware (separate door)" no, because that is an editorial aside and belongs in the
info modal. Knowing which piece of the stack you are looking at is situational awareness
worth carrying in the label.

Empty states say what the expected state is. "None recorded this boot. Quiet is the expected
state." beats "No results."

## 8. The data plane

`Store` is a singleton holding one snapshot object, plus a `Process` per collector.

**Partial refreshes merge, they never replace.** The CLI supports `--only <sections>` and
omits everything else, so a fast tick that replaced the snapshot would blank every slow page
for a frame. Merge into a **new** object and reassign: mutating in place does not
re-evaluate bindings.

Tier the refresh by what the data costs and how fast it actually changes:

- **Event-driven** wherever something already announces itself. A `journalctl -f -n0` follow
  or a `pw-mon` is a change notification you do not have to pay for. Debounce hard so a
  burst costs one refresh, not twenty.
- **Fast poll** only for state that changes without logging.
- **Slow poll** for everything expensive.
- **On demand** for anything that costs seconds. Render the cheap list first, fire the
  expensive collector after, merge when it lands.

**Every process one of these spawns is an execve record in the LAUREL flight recorder
the Security section displays.** A naive collector was measured at 258 execve syscalls per snapshot
and was one of the top continuous noise sources on this machine. Batch aggressively: one
`systemctl show` for every unit, one `jq` assembling the snapshot, shell builtins instead
of forks.
Measure with `strace -f -e trace=execve -c` before assuming.

Add a watchdog. Every refresh path guards on `running`, so a collector wedged on a hung
daemon freezes the window silently. Compare `Date.now()` against the last full refresh and
put a sentence in the error bar.

**Bound every retry, and make the not-ready path cheap.** A "keep trying until the data
arrives" timer with no cap is an unbounded execve source the moment the thing it waits for is
broken rather than slow, and it fails silently — the widget just stays dim. Disk Manager's bar
capsule retried a cold read every 60s forever, and its cold read was the *expensive* one,
because it fell through to a fallback that ran every collector unprivileged: 43 execve a
minute, indefinitely, on a machine whose collector had failed. Both halves were wrong. Cap the
attempts, and make the answer for "nothing has been collected yet" a constant rather than a
computation — a bar widget needs one glyph, not a snapshot.

### Failing honestly

Each JSON section is independently failsafe: it can never emit invalid JSON, because one
empty collector would take the whole snapshot down with it. Each section **degrades into a
field that says exactly what is missing**, never into a dead pane and never into a plausible
default. A missing section means "not collected yet" and must never render as "this host has
no firewall".

## 9. Actions

Three shapes, in order of preference:

1. **`detach(argv)`** — fire and forget for something that needs no tty.
2. **`term(cmd)`** — open the house terminal (ghostty) for anything needing sudo, a typed
   confirmation, or scrolling output. Append `; ec=$?; echo; printf '... exited %s, press
   enter to close' "$ec"; read -r _` so the outcome survives the command.
3. **`systemctl --user start <unit>.service`** for long work. It gets `Nice=19` and idle IO,
   and it survives the window closing. A raw child does not.

Every action restarts a 4 second `postAction` timer that refreshes. The effect lands when
the terminal finishes, not when it launches, and this catches the quick ones without the
user reaching for Refresh.

**Anything that changes the machine gets a `Modals.confirm` first.** The application is not
enforcing, the CLI will ask again. The modal exists so you know what is about to happen
before a terminal appears, which bare buttons did not tell you.

## 10. Keyboard

These are windows, not bar popups. They take focus and must be drivable without a mouse.

```
1-9, 0     jump to page N of the current section (0 is the tenth)
j / k      next / previous page (also Down / Up)
[ / ]      previous / next section
/          focus the search field
Ctrl+R     refresh
Esc        peel one modal, or quit when nothing is open
q          quit
```

_Amended 2026-09-04: `[` / `]`, `/` and `0` came with the one-window consolidation of
2026-08-29 (`desktop/system-settings/app/shell.qml`), where pages sit under sections._

Dynamic pages change nothing here: digits address the page list positionally whatever
it currently contains. What digits must NOT do is mutate the system — in Workspace
Layout they select a workspace's page and never switch the session, because a browse
that yanks the screen is a browse nobody repeats.

While a modal is open, navigation belongs to the page underneath and the handler returns
early. Escape **quits** rather than hides, for the reason in §12.

**The key map is documentation, not furniture.** The footer names nothing beyond a quiet
"keyboard shortcuts" row that opens the full map as a Docs topic; the map itself never
appears as footer prose. A key list inlined under the liveness row wrapped across three
ragged lines the day the map grew past four entries, and every future key would have made
it worse — a Docs topic grows for free. The same footer rule as §14's liveness row:
anchor the edges and elide the middle, so no footer row can ever overflow its rail.

## 11. Borrowing

The rule changed with the consolidation, and the change is itself the old rule applied.

**Inside the one application: one shared library.** The root of `app/` owns the single
`Theme`, `Modals`/`ModalLayer`, `Menus`, `DragController`, and component set; sections
import them and never carry copies. Copy-don't-import existed to decouple programs with
different release rhythms, and inside one program it protected nothing — the five
drifted copies of `Theme.qml` were the evidence. A section that needs something a shared
component lacks grows the shared component.

**Between the application and everything else that is still separate** — the Noctalia
bar plugins (`sc-niri-desktops`, `sc-privacy-dot`, the gear) — the old rule stands:
share a vocabulary, not a library. Copy deliberately, record drift here, never import
across process boundaries.

**What must not diverge anywhere:** the token names and scale (§4), the health semantics
(§6), and the CLI-is-the-brain rule (§1). Those three are what make every surface read
as one system. Everything else is free.

## 12. Traps found the hard way

Each of these cost real time. They are listed because none of them produce an error message.

**`pragma Singleton` and braces in the header comment.** Never put an opening brace in a
comment above `pragma Singleton`. Quickshell finds the pragma with a naive scan and stops at
the first brace it sees, so a brace in a leading comment makes it read the pragma as being
inside the object and register the file as an ordinary component. There is no error. The
type resolves to something with none of its properties and every binding against it fails at
runtime. Cost: one hour, 2026-08-09.

**This trap is most often reintroduced by the comment warning about it.** Disk Manager's
`Docs.qml` hit it a second time on 2026-08-17, in a header that explained the trap and then
quoted the offending shape verbatim — one pair of braces inside the sentence describing what
not to write. `Docs.topics` was undefined, so every `InfoDot` in the application evaluated
`visible` to false and all twenty explanations were unreachable. No error, no warning at
startup beyond four `TypeError` lines that read as a harmless race. **Describe the shape in
words; never quote the punctuation.** Regression check, cheap enough to run on every app:

```sh
for f in $(grep -rl '^pragma Singleton' --include='*.qml' modules/); do
  r=$(grep -n '^pragma Singleton' "$f" | head -1 | cut -d: -f1)
  awk -v R="$r" 'NR<R && /\{/ {print FILENAME": brace above pragma at line "NR}' "$f"
done
```

**Closing the window does not end the process.** Quickshell leaves the instance running with
no window when you click the titlebar X. Because `<tool> gui` asks Quickshell's instance
registry whether a window is open, the next launch reports "already running" and raises
nothing. The application then appears to stop opening, permanently, until the stray
process is killed. Found as a live zombie that had run six hours with zero windows,
eating every launch. **Always `onClosed: Qt.quit()`.** The signal is `closed`; closing
does not clear `visible`, so a visibility handler never fires.

**`gc` is a reserved name, as a method *and* as a property.** QML's JS engine owns `gc()`
for its garbage collector. `function gc(n)` in a singleton fails the whole file with
"Illegal method name", and because every other singleton imports that one, the error
presents as five unrelated types being unavailable with the real cause on the last line.
`readonly property var gc:` on a page fails the same way with "Illegal property name", and
that one only surfaces as a `Loader.Error` at the moment you navigate to the page, not at
startup. Both were hit building NixOS Manager, an hour apart. Name them `prune` and
`prunePlan`.

The general form: read the error from the BOTTOM up. QML reports the import chain first and
the actual fault last.

**`font.family: undefined`.** QML rejects it and warns once per instance. Use
`Qt.application.font.family` for the non-mono branch of a conditional.

**A `Loader` that fails is silent unless you make it loud.** `onStatusChanged` with a check
for `Loader.Error` writing into the error bar is the difference between "that page is blank,
odd" and a red banner naming the file. Both multi-page applications do this and both have
been saved by it.

**`pgrep -f` for the running check.** It matches any shell that merely *mentions* the
command line, including the one running the check, so the application looks permanently
open.
Use Quickshell's own registry: `qs -c <name> list | grep -q 'Process ID:'`.

**Reassign, do not mutate.** Mutating a `var` object in place does not re-evaluate bindings.
Build a new object and assign it.

**Inline components cannot see outer ids.** `component Foo: Item` is its own scope: a
reference to an id from the surrounding file resolves to nothing at runtime, silently
for properties and loudly only when a function call fails. Pass everything an inline
component needs as properties, and declare it as a direct child of the file's root
object — nested deeper it does not parse. Cost a rewrite of both drop-gap components,
2026-08-22.

## 14. Interactive surfaces: drag, drop, and live mutation

Workspace Layout is the first application here whose surface *changes the machine by
direct manipulation*, and these are the rules that made that safe on top of a model
that refreshes underneath the pointer. They bind any future surface of the same kind.

**One affordance: the grip.** Anything draggable carries the same drawn six-dot grip
(two columns of three, drawn rectangles — same reasoning as the InfoDot glyph).
Elements too small to spend the width (window tiles) reveal the grip on hover and keep
the whole element as the handle. Nothing is secretly draggable: if it has no grip, it
does not drag.

**Mechanics: proxy items, not moving delegates.** The visible delegate never moves.
The drag moves an invisible 1×1 proxy child carrying `Drag.active` and `Drag.keys`;
`DropArea`s answer by key. Seed the proxy at the press point in ITS PARENT's
coordinates (the press position is already in them). A singleton (`DragController`)
holds what is being dragged — kind, payload, ghost label — so a `DropArea` reads the
payload at drop time instead of smuggling it through mime data, plus the one overlay
Item reference every draggable maps its pointer into.

**The ghost is a label, not a picture.** A small accent-bordered pill naming what is
carried follows the pointer in a window-topmost layer. Dragging a picture of the thing
invites pixel-perfect docking expectations the drop targets do not have.

**Freeze the model while a gesture is in flight.** A live surface refreshes on events;
a refresh that rebuilds delegates mid-drag destroys the DropArea under the pointer.
The Store queues model application while a drag is active and applies the newest
snapshot on release (`Store.setFrozen`). This is the load-bearing rule; the rest is
styling.

**Drop targets say so, in one language.** Insertion gaps are invisible until a
compatible drag hovers them, then a 2px accent line. Container targets (a lane
strip, a sidebar entry) fill with `Theme.selection` and take a 1px accent border, and
where there is room they say what the drop will do ("send window to this workspace").
Targets disable while `Store.busy` — a queue of half-applied gestures is how state
diverges.

**Sidebar entries are drop targets.** With one page per subject, the destination of a
cross-page drag is usually not on screen; the entry stands in for the page. This is
what makes subject-per-page navigation compatible with drag-and-drop at all.

**Mutations answer, and the answer is shown.** Every mutating verb returns a status
line: `ok`, `busy`, or `refused: <reason>`. `busy` retries briefly (a compositor
settle is ~250ms); `refused` lands in the error bar VERBATIM — the refusing side wrote
the reason, the window does not paraphrase it. `ok` means *dispatched*, and the next
model read is the confirmation.

**Honest refresh beats optimistic UI — measure before faking.** With the model read at
~30ms, dispatching, showing "working…", and letting the refresh land the truth is
faster than local reordering fakery and can never disagree with reality. Optimistic
application is a last resort for slow backends, not a default.

**No Refresh button when refresh is event-driven.** A prominent Refresh next to a
"live" badge reads as two controls for one job. Liveness lives in the sidebar footer —
a small dot plus "live" or "polling — up to 10s behind" — and `Ctrl+R` remains the
manual override. A visible refresh control is only justified when the surface has no
event source at all.

**Selection is not session state.** Choosing what the window SHOWS (sidebar
selection) and changing what the SESSION IS (switching workspaces) are different acts
with different affordances: click selects, an explicit button switches, and the gold
dot marks the session fact. The shown page follows the session's own changes until
the user picks a page by hand; it snaps back to following on the next external
change.

**A subject's page carries its whole verb set.** If the sidebar lists a thing, the
thing's page must be able to do everything the system can do to it — rename, save,
close, redeploy — with destructive verbs behind `Modals.confirm` and per-row verbs
(a lane's close) on hover. A noun the user can see but not act on from where
they see it is a scavenger hunt. Creation lives in the section that lists the noun
(a "+ New …" row), and doubles as a drop target when a drag can seed the new thing.

**Success notices are sentences.** "Moved Email to 2 - Trading", never
"move lane: done". The caller composing the action holds the names; the Store
displays what it is handed. Refusals stay verbatim — the refusing side wrote the
reason.

**Button labels name the act, without a trailing ellipsis.** "Save layout", not
"Save layout…": every consequential act already opens a confirm or a prompt, so the
ellipsis restated the house rule as punctuation. Page-level actions sit
right-aligned as a cluster, apart from the title they act on.

**Row actions scale by collapsing into an anchored menu.** Two inline hover
controls is a row's ceiling; an action that chooses among N targets ("Move to")
is a menu from the start, and the third action of any kind sends the overflow
into one. The menu is a singleton pair like the modal stack (`Menus` state,
`MenuLayer` drawing): one open at a time, anchored to the control that opened it,
clamped inside the window (opens upward near the bottom, leftward near the
right edge), Escape peels it before anything else. Menus choose TARGETS; modals
gate CONSEQUENCES — a destructive menu row still opens the confirm, in the
danger tone in both places. Where a menu duplicates a drag, that is the point:
the gesture is the fast path, the menu is the discoverable one, and they run
the same verb.

## 13. Packaging

The pattern, from `system-settings.nix`:

- **The CLI is a `pkgs.writeShellApplication` installed system-wide**, not a Home Manager
  package. Noctalia bar widgets are systemd user services that resolve
  `/run/current-system/sw/bin`, and anything the bar might call has to live there.
- **The CLI script is split by concern and concatenated** in `text = builtins.readFile ./a.sh
  + ...`. Dispatch comes last, so every `cmd_*` is defined by the time the `case` runs.
- **The QML directory is a whole-directory out-of-store symlink**
  (`config.lib.file.mkOutOfStoreSymlink`) into `~/nixos`, so **QML edits go live on the next
  launch with no rebuild**. Use per-file links only when something else writes into the same
  directory, which is true for Noctalia plugin dirs and not for one of these.
- **`<tool> gui` is idempotent**: if an instance is registered, ask niri for the window by
  `app_id` and `title` and focus it rather than starting a second one.
- **A desktop entry**, so the app is launchable from the desktop and not only from a shell.

Runtime dependencies go in `runtimeInputs`. Things resolved from the ambient PATH on purpose
(sudo, `nixos-rebuild`, the user's `claude`) are documented as such in the module header,
with the degradation named.

**`runtimeInputs` makes a tool visible to the CLI and to nobody else, so never answer "is this
installed?" with `command -v`.** `writeShellApplication` prepends those inputs to PATH, so
inside the script every one of them resolves; in the terminal the same tool tells the operator
to open, half of them do not exist. Disk Manager's Tools page listed smartctl and restic with a
green dot and a live button on exactly that mistake — both were in `runtimeInputs` and neither
was in `environment.systemPackages`. Check the profile directories the user actually resolves
from (`/run/current-system/sw/bin`, `/etc/profiles/per-user/$USER/bin`, `~/.nix-profile/bin`),
and if the application tells someone to run a tool by hand, install it: `media-vault.nix`
installs cryptsetup and btrfs-progs for that reason alone.
