# 2026-08-26_job-watcher-app.md: a manager for the jobs nobody watches

_Captured 2026-08-26. Status: **candidate work, not scheduled.** Occasion: moving the log
archiver's timer to an hour the workstation is more reliably awake, and realising there was
no way to answer "has it been running?" without `systemctl list-timers` in a terminal.
Subject: the periodic jobs this machine runs on its own._

## The gap

This machine runs **18 periodic jobs** — 14 system timers and 4 user timers (_2026-09-04:
14, 10 system and 4 user, the restic timers gone with restic off_) — and there is no
place to see them. Backups, snapshots, scrubs, store verification, GC, fwupd refresh, the
log archive, dotfile drift, nix-index, the disk-manager collectors. They run at night, they
report to the journal, and the journal vacuums within days.

The failure shape is the one this repo keeps meeting: **a job that silently did not run
looks exactly like a job that ran with nothing to do.** The `ld_preload` osquery query
errored every hour for weeks and read as a clean result. Four disk-manager collectors
returned false green. A timer whose `OnCalendar` lands while the machine is asleep is the
same bug with a schedule attached — `Persistent = true` catches it at the next boot, but
nothing anywhere says whether that happened, or how late, or how often.

The log archiver is the case that made this concrete, because its miss is not recoverable:
a day that ages out of LAUREL's live window unarchived is gone, and the only signal today
is the absence of a file nobody is looking at.

## What already exists

`backup-status` (a first-party Noctalia bar widget) does precisely this for **2 of the 18**:
it polls systemd every 60 seconds for each restic job's last-run age and result, shows a dim
"off" for a job that does not exist yet, and clicks through to the Security Manager. The
pattern is proven and the generalisation is obvious. This item is largely "do that for
everything, with somewhere to click into".

The suite it would join: Nixos Manager, Security Manager, Disk Manager, Device Manager.
A job watcher is the fifth concern and sits across all of them — most of the 18 timers
belong to a manager that already exists, which is an argument for one shared view rather
than a jobs panel bolted onto each.

## What it should own

- **Every timer, system and user, in one list**: next run, last run, last result, how long it
  took, and how many consecutive runs have succeeded.
- **Lateness as a first-class state**, distinct from failure. A job whose schedule was missed
  because the machine was off is not broken, but it is not fine either, and today those are
  the same colour.
- **A "should have run by now" alarm** for jobs where a miss loses something, driven by the
  job's own deadline rather than a fixed threshold. The archiver's deadline is the live
  window; a scrub's is months.
- **Click-through to the journal** for the selected run, which is the thing a terminal does
  well and a dashboard usually gets wrong by summarising instead of linking.

## Open questions

1. **Its own app, a page in an existing manager, or both?** A bar widget answers "is anything
   overdue" at a glance; a full page answers "what happened last Tuesday". `backup-status`
   suggests the widget half is cheap and the two are complementary.
2. **Does it absorb `backup-status` or sit beside it?** Absorbing is cleaner and costs a
   working widget; leaving both risks two answers to one question.
3. **Where does history come from?** systemd keeps last-run state but not a series, and the
   journal is vacuumed within days. A series means a small state file, which is the
   disk-manager collector pattern and carries that pattern's false-green risk with it.
4. **Does it schedule, or only watch?** Watching is the whole ask. Editing an `OnCalendar`
   from a GUI would fight the declarative config, which is a reason to keep it read-only.

Related: `subsystems/security/logging/2026-08-25_log-retention-plan.md` for the archiver and
why its miss is the expensive one, and `subsystems/storage/` for the backup and snapshot
timers that make up most of the list.
