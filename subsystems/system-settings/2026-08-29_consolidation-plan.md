# 2026-08-29_consolidation-plan.md: one System Settings window

**Status:** planned 2026-08-29, implementation starting the same day. Phase progress is
recorded in the phase table below, which is this document's only status copy.

## Intent

Five homegrown Quickshell applications (Security Manager, Disk Manager, NixOS Manager,
Device Manager, Workspace Layout) merge into one application: **System Settings**. One
window, one CLI (`system-settings`), one bar icon (a gear, immediately left of the keybind
cheatsheet), one keybind (`Mod+Shift+Period`). The seven right-bar app pills and the
apps-group machinery that arranges them are removed. Noctalia keeps the shell: bar,
notifications, lock, idle, launcher, tray, color engine. Nothing here builds inside
Noctalia, because Noctalia v5 is a C++ rewrite with no QML
(`subsystems/desktop-shell/2026-08-27_noctalia-v5-migration.md`) and a standalone
Quickshell app survives that migration untouched.

This is a long-running surface: future facets of the machine (the periodic-timer watcher
in `backlog/2026-08-26_job-watcher-app.md`, and whatever comes after) land as new
sections of this one window. The section checklist at the end is the contract for adding
them.

## Decisions

- **D1 — The CLIs stay where they are; only the faces move.** `security-manager`,
  `disk-manager`, `nixos-manager`, `device-manager`, `wslayout` remain the brains, owned
  by their domain modules, unchanged in behavior. System Settings spawns them exactly as
  the five windows did. The CLI-is-the-brain rule
  (`subsystems/app-design/quickshell/2026-08-17_style-guide.md`) is untouched.
- **D2 — One shared component library inside the app.** The style guide's copy-don't-import
  rule existed to decouple applications with different release rhythms. Inside one
  application it protects nothing, so the merge builds the single `Theme` and component
  set the suite never had. Between the app and the remaining Noctalia plugins the old rule
  still holds.
- **D3 — A normal `FloatingWindow`, not an overlay layer.** A monitoring surface is a
  window wslayout can place and that can sit beside a terminal. The cheatsheet overlay
  pattern fits a transient reference, not this.
- **D4 — The app lives at `modules/features/desktop/system-settings/`.** Presentation is a
  desktop concern; the brains stay domain-owned. No new top-level feature genre.
- **D5 — The gear aggregates health.** A new `system-settings barstate` takes the worst of
  the domain CLIs' bar states (`disk-manager barstate`, `nixos-manager barstate`,
  `device-manager barstate`, `wslayout barstate`, and `security-manager status --json`
  mapped from its pipeline states). Rank: bad > warn > off > ok, so a surface with no data
  can never read green (the never-a-false-green rule).
- **D6 — The privacy dot stays.** `sc-privacy-dot` is a live mic/camera/screen indicator,
  not an app pill; removing it would silently drop a security signal. It keeps its
  `right[0]` pin. Flagged for review since "all icons" could be read to include it.
- **D7 — Stock Noctalia widgets stay.** MediaMini, Tray, Battery, and the declared tail
  (cheatsheet, Launcher, NotificationHistory, Volume, Brightness, ControlCenter,
  SystemMonitor, Clock) are untouched, as is the left-bar workspace strip
  (`sc-niri-desktops`). The consolidation removes exactly the seven app pills.
- **D8 — Old `gui` subcommands redirect.** `disk-manager gui` and siblings become
  `exec system-settings gui <section>`, so muscle memory and every existing script keep
  working. The desktop entries of the five apps are replaced by one System Settings entry.
- **D9 — Sections load lazily.** Each section owns a Store singleton whose collectors
  start on first navigation to that section. The global Overview page reads
  `system-settings barstate` instead of the section Stores, so an open window runs only
  the collectors for sections actually visited.
- **D10 — Accepted losses**, all revisitable: the backup-status pill's per-job glance
  (its warn conditions already feed `disk-manager barstate`, so the gear inherits the
  signal; detail lives in the Storage section); the colorpicker pill's Eyedropper
  launcher/kill affordance (Eyedropper stays launchable from the app launcher;
  middle-click-kill has no replacement); the old Workspace Layout shell's stats line
  and per-section stream-liveness footer (the monolith footer describes the rollup
  only — a wedged section still announces itself through the error bar, which
  re-raises while the wedge persists); and digit/j-k stepping across dynamic
  workspace pages (reachable by click, follow, and IPC; j/k from one steps relative
  to the section's Layouts entry).

- **D11 — Navigation is a rail and a column, not one list (2026-08-30).** The first
  build's single grouped sidebar reproduced the shape macOS Ventura's System Settings
  is criticized for: one long linear list in a landscape window. Redesigned to three
  panes — a 64px icon rail of sections (drawn glyphs, warn/bad attention dots from the
  rollup), a 210px page column for the selected section with search at its head, and
  the content pane. Chosen over an accordion (parent-hopping costs a click per switch
  and collapse fights the workspaces drop targets) and over drill-in (hides siblings,
  adds a click everywhere). Search matches page and section names globally; keyboard
  becomes j/k within the section, bracket keys across sections, slash for search. The
  workspaces column is the old standalone sidebar unchanged, drop targets included.

## Architecture

```
modules/features/desktop/system-settings/
├── system-settings.nix        module: CLI, app symlink, desktop entry, gear plugin, option
├── system-settings.sh         cmd_barstate, cmd_gui, dispatch
├── app/
│   ├── shell.qml              window, grouped sidebar, loader, keys, IPC nav
│   ├── Theme.qml  Nav.qml  Modals.qml  Menus.qml  DragController.qml  Docs.qml
│   ├── Card.qml KVRow.qml AButton.qml StatusDot.qml InfoDot.qml
│   ├── ModalLayer.qml MenuLayer.qml SettingsMark.qml OverviewPage.qml
│   ├── security/     SecurityStore.qml SecurityDocs.qml <pages, ReportBody, EventList>
│   ├── storage/      StorageStore.qml StorageDocs.qml <pages>
│   ├── nixos/        NixosStore.qml NixosDocs.qml <pages>
│   ├── devices/      DeviceStore.qml DeviceDocs.qml <pages>
│   └── workspaces/   WorkspaceStore.qml WorkspaceDocs.qml <pages, drag machinery>
└── plugin/
    ├── manifest.json  Main.qml  BarWidget.qml     sc-system-settings, the gear
```

- **Sidebar:** one scrollable list, section headers over page rows (the grouped pattern
  Device Manager already used), Overview at the top. The Workspaces section's entries are
  dynamic (the wslayout page model) and its entries stay drop targets.
- **Navigation:** `Nav.current` is a section-qualified key (`"security:updates"`,
  `"workspaces:desktop:3"`, `"overview"`). Keyboard is the wslayout superset: Menus gate
  first, then modals; Esc peels; digits 1–9 and 0 address the visible list positionally;
  j/k step across sections. An `IpcHandler` exposes `open(key)` so
  `system-settings gui <section>` can land on a section in a running instance.
- **Singletons merge as follows.** `Theme` is the union (the five differ only by
  additions: `parked`, `bytes` with the TB branch, `ago`, `duration`, `temp`,
  `pctColor` — no conflicting token exists). `Modals`/`ModalLayer` take the wslayout
  version (the superset, including the `plan` kind) plus any kind the others carry that
  it lacks. `Docs.topics` is assembled from the per-section Docs singletons; duplicate
  topic keys are a build-time defect of the merge and get section-prefixed.
- **Stores** keep their per-app refresh tiers exactly (event followers, debounces,
  watchdogs, revive caps), renamed per section, each gaining `started`/`start()` so
  nothing runs before its section is visited.
- **The window** is 1320×880 (min 1100×700), title "System Settings", `qs -c
  system-settings`, `onClosed: Qt.quit()`, idempotent raise by app_id + title.

## What is removed, and how the live state converges

Nothing in the repo currently deletes a bar widget or a plugins.json state, so the gear
plugin's login oneshot carries a one-time cleanup modeled on the sc-airlock rename
migration: delete the seven `plugin:sc-*` widget entries from `settings.json` and their
`plugins.json` states. Deleted wholesale: the seven plugin dirs, `noctalia-apps-group/`
(module, GroupCapsule, order state, capture units), the five `app/` dirs, the five
desktop entries, the five `noctalia-<app>` oneshots. `noctalia-bar-order.nix` gains
`plugin:sc-system-settings` at the head of its declared tail (which both places and
creates the widget) and drops the dead units from its `After=` list. Everything else in
`workspace-layout.nix` (track/session units, presets symlink, the CLI) stays.

The keybind is one `config.kdl` line in the house spawn form, under an existing section
header, `repeat=false`; the cheatsheet picks it up from `config.kdl` on its next refresh.
The xremap mac layer has no Period chord and matches exact-only, so nothing intercepts it.

One hazard of that convergence fired exactly once, at the cutover itself. The shell
restarted at 22:56:01 and read a settings.json still carrying the seven retired widget
entries; the cleanup oneshot rewrote the file one second later. That first shell built
widgets for plugins no longer on disk and spun a full core silently — no journal spam,
no file churn, a pure QML loop — for eighteen hours until restarted. Every later shell
start reads the already-clean file, so the hazard cannot recur; it is recorded here
because a silent 100% core with a healthy-looking bar is exactly the symptom shape
worth recognizing.

## Phases

Each phase is one or more conventional commits, pushed when verified. This table is the
status record; amend it as phases land.

| Phase | Content | Status |
|---|---|---|
| P1 | This plan, README tree line | done 2026-08-29 |
| P2 | Foundation: module, CLI, app shell, shared library, Overview | done 2026-08-29 |
| P3 | Sections: security, storage, nixos, devices, workspaces (one commit each) | done 2026-08-29, plus a review-fixes commit |
| P4 | Cutover: gear plugin, bar order, apps-group and pill removal, cleanup | done 2026-08-29, one commit with P6 |
| P5 | Keybind Mod+Shift+Period | done 2026-08-29 |
| P6 | Remove old app dirs, redirect old `gui` subcommands, doc rides | done 2026-08-29, folded into the P4 commit (same files) |
| P7 | Style-guide amendment (D2 recorded as the rule for inside-one-app) | done 2026-08-29 |
| P8 | Navigation redesign to rail + column + search (D11) | done 2026-08-30 |

Known defect folded into P3: the Security Manager window has been unlaunchable since the
Airlock rename (`Security ManagerMark {` in its shell.qml, an invalid type reference);
the migrated section fixes it by carrying the mark component under its real name.

## Verification

Per phase: `nix fmt`, `statix check`, `deadnix`, `nix flake check`, `nixos-rebuild
build`. Before cutover: headless render of the app (the cage + `qs -p` + grim harness;
any QML warning is a defect), plus the singleton brace-scan from the style guide. After
cutover switch: the bar shows the gear and no app pills (verified by reading
`settings.json`, not by screenshot), `system-settings gui` raises one window, each
section's first page renders, `system-settings barstate` returns the worst-of object,
and the redirected `gui` subcommands land on their sections.

## Adding a section later (the contract)

1. The facet starts as a CLI subcommand emitting JSON, owned by its domain module. The
   app never grows a brain.
2. A new directory `app/<section>/` with `<Section>Store.qml`, `<Section>Docs.qml`, and
   pages built from the shared library. No copies of shared components.
3. Register the section in shell.qml's section list and, if it should tint the gear, in
   `cmd_barstate`.
4. Docs topic keys are section-scoped; a collision with another section is a defect.
5. The section's record lives in this subsystem or its domain's, never in both.
