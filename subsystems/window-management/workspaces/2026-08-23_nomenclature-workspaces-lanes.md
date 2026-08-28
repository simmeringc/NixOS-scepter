# Refactor: the nomenclature is workspaces and lanes

## Metadata
- timestamp: `2026-08-23T02.50.00`
- spec_type: `refactor`
- spec_number: `004`
- description: `nomenclature-workspaces-lanes`
- status: applied 2026-08-23 (tiers 1-3: UI strings, plugin/config comments, docs
  and README); tier 4 (remaining niri module comments) in the same pass; the
  frozen layer below is deliberate and listed
- subject: everything user-visible under `modules/features/desktop/niri/`,
  `subsystems/window-management/`, related recovery/keybinds/notifications
  records, README

## The mapping

One switch, both directions at once:

| Concept | Was | Is |
|---|---|---|
| Top-level container: the bar pills (1, 2, 3), Mod+Alt digit chords, macOS-Spaces analog | desktop | **workspace** |
| Per-output niri workspace inside a container: the digit-row pills (1-8), Mod+1..9, Hyper+N/R/Q | workspace (UI) / lane (plugin internals) | **lane** |

The plugin's internals half-anticipated this: it always called content
workspaces "lanes" and only the UI and docs said "workspace" for them. The
containers were "desktops" everywhere. Now every user-facing surface says
workspaces containing lanes.

Writing rule for prose that touches niri's API: niri's own term for a lane is
"workspace" (`focus-workspace`, `niri msg workspaces`). Cite API names verbatim;
call the thing a lane in our own words.

## The frozen layer

Renamed nowhere, on purpose - each is wire format, persisted state, an API, or
another owner's vocabulary. Renaming any of these is its own migration, not a
prose sweep:

- niri action names and JSON fields (`focus-workspace`, `workspace_id`, ...)
- the `desk:` workspace-name prefix on anchors and parked lanes (live session
  state)
- plugin settings.json keys (`activeDesktop`, `dynamicDesktops`, `laneOrder`,
  `foreignMembers`, `displayNames`, `lastFocused`)
- IPC verb names (`addDesktop`, `renameLane`, `closeWorkspace`, ...) and their
  JSON payloads - callers span config.kdl, wslayout, and a noctalia patch
- the `sc-niri-desktops` plugin id (plugins.json state, every call site), layer
  namespaces, systemd unit names
- file and directory names (`niri-desktops/`, `workspace-layout/`,
  `hide-spare-lane/`, `noctalia-lane-rename/`) and `my.*` option names
- patch bodies (editing one forces a noctalia rebuild)
- ~~the wslayout tree's own strings~~ - swept later the same day: the parallel
  session's "changes" turned out to be pure index debris (staged deletions of 15
  files whose on-disk copies were byte-identical to HEAD; the index was repaired
  with `git restore --staged`), so the tree was safe all along. 106 UI strings
  and all comments now speak workspaces/lanes; the Docs sections are keyed
  `workspace`/`lane` with their InfoDot topics re-pointed; CLI verbs, flags,
  preset JSON fields, and `wslayout desktop/lane` usage-verb citations stay
  frozen (help placeholders read `<workspace>`/`<lane-name>`)
- the niri-control Claude skill (`modules/features/ai/claude/skills/niri-control/`):
  its prose speaks niri's own IPC vocabulary and its trigger phrases are what a
  user says aloud - resweep deliberately, not mechanically, when revisited
- DE-sense "desktop" (desktop environment, remote desktop, desktop
  notifications, .desktop files) and foreign-OS vocabulary in comparison prose
  (Windows' "virtual desktops")

## How the sweep ran

Comment-lines-only in code (identifiers and strings untouched by the sweep;
user-visible strings renamed by hand, ~80 of them), whole-text in docs. A masked
simultaneous double swap - desktop→workspace and workspace→lane through
placeholders so the first rename cannot feed the second - with masks for
backticked spans, hyphenated/dotted tokens (API names, paths), and DE-sense
phrases. Hyphenated PROSE compounds (per-desktop, hidden-desktop,
workspace-switch) were over-protected by the token mask and fixed by classified
hand passes; so were ALL-CAPS instances, product names ("Workspace Layout"
manager), foreign-OS lines, and the degenerate "a lane is a content lane" class.
Every leftover desktop/workspace word in the swept files was audited against the
frozen list.

Post-pass audit (same day): the tier ordering had one casualty class - tier 1
set the cheatsheet section headers to the new names, then tier 2's mechanical
comment sweep re-swapped them, leaving BOTH sections reading "Lanes"; the
container header is restored to "Workspaces". The same audit swept what the
first pass had deferred or missed: the niri-control skill (deliberate rewrite
with a vocabulary note teaching the mapping and which IPC layer owns which
level), the app-design style guide and the pairing runbook's system-sense
lines, and one more "lane lanes" degenerate in niri-desktops.nix. Still frozen:
the wslayout tree (its session is still mid-surgery) and quoted UI copy in the
style guide that cites wslayout's current strings.
