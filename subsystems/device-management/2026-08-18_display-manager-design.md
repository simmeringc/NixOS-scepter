# Display management: Display Manager

_Snapshot: 2026-08-18. Status: **built**; the CLI and the app exist at
`modules/features/desktop/display-manager/` and the bar capsule ships with them. What is
proven and what is not is recorded per feature in the sections below. Amended 2026-09-04:
the module is `modules/features/desktop/device-manager/` (renamed 2026-08-19) and holds the
CLI only; the pages are the Devices section of System Settings
(`system-settings/app/devices/`) since 2026-08-29, and Airlock below is Security Manager
now._

The fifth Quickshell application, and the subsystem for the concern it owns: the outputs.
What panels exist, where they sit in the layout, what they show (color, brightness), and
who else is watching them (streams). Built to the house style in
`subsystems/app-design/quickshell/2026-08-17_style-guide.md`; this document records what is specific
to this application, not what the guide already says.

## 1. Why this exists

The controls all exist; the view does not. On 2026-08-18, in one evening: the Sunshine
stream connected to a 512x384-logical desktop because a forced connector fell back to its
no-EDID mode; a TV powered on and silently became a fourth output, unreachable by the
pointer, showing an empty desktop with a bar on it; and answering "what is going on with
my displays" took `niri msg outputs`, `/sys/class/drm` reads, a Sunshine log tail, and a
conf file, from a shell. Placement is `niri msg output` calls. Brightness is `ddcutil`.
Color is a runtime mode file under `~/.config/niri/`. Streaming state is
`systemctl --user` plus a log. Each is a fine CLI and none of them is a picture.

macOS answers this category with BetterDisplay. This machine answers it the way it
answers updates (Airlock, since renamed Security Manager), composition (NixOS Manager), disks (Disk Manager), and window
layout (Workspace Layout): a CLI that emits JSON, and a Quickshell face over it.

## 2. Boundary

Each application's boundary is drawn against its siblings:

- **Airlock** (now Security Manager) owns change that has not happened yet.
- **NixOS Manager** owns what the system currently is.
- **Disk Manager** owns the hardware the system is stored on.
- **Workspace Layout** observes window layouts: which window, which lane.
- **Display Manager owns the glass**: outputs, their arrangement, their color and
  brightness, and the streams that duplicate them.

The seam with Workspace Layout is outputs-versus-windows: Workspace Layout draws what is
*on* the lanes; Display Manager draws where the lanes' outputs *are*. The seam with the
color-management subsystem is control-versus-measurement: this application reads and
switches the clamp mode; the measurement pipeline (meter, patches, calibration) stays in
`color-management/tools/` and is not a page here. The same rule that keeps the Moonlight
stream out of color judgment keeps this app out of colorimetry: it is a control panel,
not an instrument.

## 3. Pages

Five, in sidebar order:

- **Overview** — every output as a card: identity (make/model/connector), mode, scale,
  position, DRM status, EDID presence, and the health rollup. The page that answers
  "what is going on" in one look.
- **Layout** — a spatial map of the output coordinate plane, drawn like Workspace
  Layout's lane map: real outputs near the origin, parked outputs in their far corner,
  with the gap between them visible instead of implied. Placement actions live here:
  snap an output adjacent to DP-3, park it, or apply a named arrangement.
- **Color** — the two layers that decide what colour the glass shows, kept apart because
  only one of them is a preference. The srgb-clamp state: runtime mode
  (`~/.config/niri/srgb-clamp-mode`, missing file = full clamp), whether the module is
  enabled in the running system, the revive oneshot's last run, and a mode switch action.
  And, since 2026-08-21, the **warm layer**: which gamma engine holds the output ramps,
  per-channel multipliers with the measured set one click away, and the night light's
  temperature dial when that engine is chosen — see
  [`2026-08-21_display-warmth-controls.md`](./2026-08-21_display-warmth-controls.md),
  which owns the layer model. A stack card at the top of the page names all three layers
  and where each is controlled. Facts, including the measured ΔE00 from the results doc,
  come from `Docs`, not recomputation.
- **Brightness** — DDC brightness (and contrast) for displays that answer it, plus the
  two measured values from the brightness ladder offered as one click each. On this
  machine the only DDC display is the LG; the VIZIO does not answer and renders as
  unsupported, honestly, rather than as a dead slider. Displays are configured by
  connector and the i2c bus is discovered per session — pinning the number was wrong by
  2026-08-21 and wrong silently (D17).
- **Streaming** — Sunshine: service state, live session (client, encoder, bitrate,
  capture output), which output the conf streams, paired clients, and the tail of
  capture errors. Actions: restart the service, flip the stream output between the DP-3
  mirror and the DP-2 dedicated desktop (the plug-day switch, exactly runbook §3's two
  conf lines), and open the web UI. Deeper configuration deliberately stays in
  Sunshine's own web UI.

## 4. Decisions

- **D1 — plain name.** Display Manager, CLI `display-manager`, matching Disk Manager and
  NixOS Manager rather than Airlock. Module at
  `modules/features/desktop/display-manager/`. _Amended 2026-09-04: Device Manager, CLI
  `device-manager`, module `device-manager/`, since 2026-08-19._
- **D2 — DDC writes are brightness and contrast only (VCP 0x10, 0x12), never color.**
  DDC color writes on the LG do not commit and corrupt the panel state until a modeset
  (found during calibration, 2026-08-18). The CLI refuses other VCPs by construction:
  there is no generic `setvcp` passthrough. Screen colour moves on the two layers above
  the panel instead, which is why those are separate surfaces rather than more VCP codes.
- **D3 — placement goes through `niri msg output`, always session-temporary.** The app
  never writes `config.kdl`. A bad arrangement cannot outlive a niri restart, the same
  safety property the pairing runbook leans on. Declarative positions stay where they
  are, in config.kdl, owned by the window-management subsystem.
- **D4 — Sunshine v1 is status plus safe actions.** Restart, mirror/dedicated flip, open
  web UI. No conf editor: the web UI already is one, and declaring
  `services.sunshine.settings` in Nix would kill it (sunshine-design §2).
- **D5 — no new display modules pulled in.** No kanshi or output-profile daemon (niri
  IPC is the placement tool and config.kdl the persistence); no ddcci kernel driver
  (`ddcutil` in userspace suffices and the kernel driver is unreliable on NVIDIA).
  `ddcutil` is already installed and the LG answers on i2c-8 unprivileged (_amended
  2026-09-04: the bus number is discovered per session, not fixed; see D17_). The
  BetterDisplay equivalent is this application, not a package.
- **D6 — an unadopted output is `warn`, not `ok` and not invisible.** The TV incident is
  the founding case: an output appearing outside the known set (DP-1, DP-2, DP-3) is
  exactly what the bar dot exists to surface. Known-set membership is by connector name
  plus EDID identity, same exact-name matching rule the desktops plugin uses.

## 5. Health

Per the guide's semantics, graded conservatively:

- **outputs** — `ok` when every known output is at its expected mode and position;
  `warn` when DP-2 sits at its 1024x768 fallback (plug missing — expected until seated,
  still not final) or an unknown output has appeared; `bad` when a known output is gone.
- **color** — the worse of the clamp and the warm layer, so the sidebar entry cannot read
  green while a card on the page reads amber. The clamp alone is `ok` when the mode file
  and the scanout state agree, `warn` when the mode is `off`, `off` when the module is
  disabled. The "zero change scare" of 2026-08-18 was a mode file silently `off` — that
  state must never render green. Warm-layer grading is in the warmth-controls doc §5.
- **brightness** — `ok` when the last DDC read succeeded; `off` for displays that do not
  answer DDC. Never `bad`: a TV that ignores DDC is not a failure. A read that fails on
  a cached bus rescans once before grading, because a renumbered bus is not a dead panel.
- **streaming** — `ok` idle or streaming clean; `warn` when the conf's output does not
  match the current interim decision or a session is disconnected-but-alive; `bad` on
  service failure or capture errors in the log tail.

## 6. Data plane

Collector costs, tiered per the guide:

- **Cheap, fast-pollable**: `niri msg -j outputs` (one IPC round trip),
  `/sys/class/drm/card1-*/status` + EDID byte counts (file reads), the clamp mode file,
  `systemctl --user show sunshine` (one call), sunshine.conf parse (file read).
- **Expensive, slow-poll or on-demand**: `ddcutil getvcp` — an I2C transaction measured
  in hundreds of milliseconds. Read on open and after a set, not on a timer.
- **Event-driven**: DRM hotplug via `udevadm monitor` on the drm subsystem (the TV
  powering on is a uevent), debounced; sunshine.log follow for session start/stop lines,
  `-n0` so history is not replayed.

One `jq` assembles the snapshot; sections are independently failsafe and degrade into a
field naming what is missing.

## 7. Bar widget

A monitor glyph in the applications cluster, `sc-display-manager`. Phase from
`Store.worst()`: dimmed when everything is expected, accent when a stream session is
live, error red on `bad`. Hover shows the one-line situation (output count, stream
state); click opens the app. No intermediate panel, same reasoning as Airlock's.

_Amended 2026-09-04: no such widget exists. The gear (`sc-system-settings`) is the only app
icon in the live right cluster since the 2026-08-29 consolidation; the situation reads
from the Devices section it opens._

## 8. Rollout

Build; enable in the host config; switch; verify the five pages against the live
machine, the TV-hotplug warn, and both Sunshine flips. Results get amended here with
dates, per house convention.
