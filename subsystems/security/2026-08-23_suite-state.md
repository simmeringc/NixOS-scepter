# 2026-08-23_suite-state.md: where the security suite stands tonight

_Snapshot: 2026-08-23, written immediately before a reboot so the day's end-state is on
record rather than in a conversation. Status: **EVERYTHING BELOW IS LIVE AND VERIFIED on
the running system** (generation built 12:07, switched 12:12, plugin migration confirmed
`active/success`). Subject: the whole `security/` feature tree; the per-document detail
lives in each document's own status block, which stays authoritative — this is the
one-page picture of a single day that touched all of them._

_**Amended 2026-08-25: the flight recorder changed shape, and one number below was
badly wrong in a way nothing surfaced.** auditd had been keeping its own raw log since
2026-08-08 — 98.7 GiB, unrotated because `num_logs` defaults to 0, growing 8.5 GB/day and
on course to fill the root filesystem in about two months. It was a third copy of the
stream LAUREL and journald already carried, in the least useful format, and nothing read
it. It is off, its 17 days were archived at 42x first, and 99 GB came back. In the same
pass LAUREL went from a 37-hour window to 7 days and every completed day now archives
permanently to the vault. See `logging/2026-08-25_log-retention-plan.md`; the sweep protocol
grew a Stage 9 for reading it._

_**Amended 2026-09-04:** two details below no longer hold. There is no Security Manager
plugin: the bar entry is `sc-system-settings`, and `security-manager gui` execs
`system-settings gui security`, the Security section of the one System Settings window
the five Quickshell apps merged into on 2026-08-29. `/var/lib/airlock` did not survive the
2026-09-03 root reinstall; only `/var/lib/security-manager/ingest` exists, created that
day. "Next" items 1 and 2 are done: the application door and the surface page landed
2026-08-29, recorded in `containment/2026-08-29_containment-status.md`._

## Live as of this snapshot

- **The suite is `security-manager`.** Airlock renamed 2026-08-23: one directory
  (`modules/features/security/security-manager/`), one CLI (`security-manager`, with
  `airlock` kept as a silent alias), config at `/etc/security-manager/`, plugin id
  `sc-security-manager` — the live Noctalia state migrated itself in place, bar position
  kept. Old ingest data stays at `/var/lib/airlock/ingest` (cited by the sweep record);
  new runs land at `/var/lib/security-manager/ingest`.
- **The confinement baseline exists and runs**: `security-surface` reports kernel
  controls, the six high-value files (all still readable by any user process — the
  honest 0% starting point), confinement coverage (0 of ~114 launchable apps), and the
  live capture surface. `--json` is the contract the app page will render.
- **The privacy dot now covers the screen**, not just mic and camera, and proved itself
  the day it landed: it names `sunshine` while a Moonlight stream is up and reads idle
  when the daemon merely waits. Known limit, recorded in the module: a novel
  wlr-screencopy client that is neither the portal nor a named recorder is invisible;
  the structural fix is the S4 security-context work.
- **Auto-updating is paused** (`my.security.manager.updates.autoPull = false`, dated
  host comment): nothing pulls on its own while the system is being set up;
  `security-manager pull` stays hand-run.
- **The day's investigation records**: the breach sweep ran clean and fully attributed
  (`outputs/2026-08-23/`), the package supply surface is mapped in three rings
  (`2026-08-23_package-surface.md`), and the sweep is now a repeatable protocol
  (`protocols/2026-08-23_breach-sweep.md`).
- **Removed from the machine**: TMOG, Buzz, herdr — each kept as a documented option in
  its subsystem record.

## What this restart itself changes

The Phase 1 kernel-parameter hardening applies on boot, so this reboot is the one that
arms it. After logging in, `security-manager overview` (or `security-surface`) is the
check; the integrity page should read the hardened sysctls as active.

## Next, in order

1. **The application door** — `my.apps.<name>`-style confinement (bubblewrap + the
   security-context launcher), Obsidian first: its 67 plugins are the top of the risk
   ranking and its working set is one vault. This is what moves coverage off 0%.
2. **The UX page** — a surface panel in the Security Manager app rendering
   `security-surface --json`, so the exposure picture lives in the bar, not a terminal.
3. **S0's remaining clipboard items** (retention clock, sensitive-hint honor, 0600 db)
   and **S2** (SSH key to a hardware token) from the Part 4 plan.
4. **Re-arm `autoPull`** when setup ends, with the Ring 2/Ring 3 questions parked in the
   package-surface doc.

The correction that shaped the plan, so it is not relearned: Landlock cannot express a
machine-wide deny-floor (allowlist-only, no deny rule); per-application confinement is
the mechanism that scales, and the crown-jewels work carries more weight for it.
