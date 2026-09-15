# 2026-08-16_storage-health-plan.md: knowing the data is okay

_Snapshot: 2026-08-16. Status: **ALL FOUR PHASES DONE. Switched and live; S2 PROVEN
2026-08-22.** S0, S1 and S2 were built 2026-08-17 as the Disk Manager, S3 landed earlier the
same day, and files have now been read back through the `disk-manager browse` path on both
repositories (`2026-08-22_restore-test.md`), which is what this plan set as S2's standard.

Proving it cost four bugs, and every one of them was this application reporting health it
had not observed — the exact failure the plan was written to prevent. The vault disk was
absent from the collector's output entirely; two units reported `success` for a run that
failed and for a run that had never happened; the monthly deep verify was re-reading one
fixed twelfth of the archive and could not have afforded even that; and `disk-manager
restore` could not restore 960 files whose names contain glob metacharacters, exiting 0
while restoring nothing. All fixed and recorded in the restore-test document._

_**Amended 2026-08-17. This plan's two design conclusions were both overridden, and the
overrides are recorded here rather than only in the code.** Read the original arguments
below as what they were: correct about the surface they had in mind, and outgrown by the one
that got built. See "What was actually built" immediately after this._

_Naming, 2026-09-04: "Airlock" throughout is the security suite, renamed `security-manager`
on 2026-08-23; `airlock` survives as an exec alias (`update-pipeline.nix`), so the verbs
quoted below still run._

## What was actually built (2026-08-17)

**The Disk Manager**, `modules/features/storage/disk-manager/`. Its own CLI, its own
Quickshell window, its own bar capsule, sitting under `storage/` beside `file-manager/`,
which is the swappable slot the restore path hands its mount to.
Six pages: Overview, Disks, Vault, Backups, Snapshots, Tools. _Amended 2026-09-04: the
window and the capsule merged into the one System Settings window on 2026-08-29;
`disk-manager gui` execs `system-settings gui storage`, and one bar gear opens it. The CLI
and the pages are unchanged._

Three things this plan decided, and what happened to each:

**1. "A separate application beside Airlock" — rejected here, built anyway.** The argument
below is that this is a section and not a program, and that two surfaces answering one
question is the failure to avoid. That held for the surface being imagined: a backup panel
plus a few disk rows.

What the scope became is every disk in the machine, SMART for ATA and NVMe separately, fill
levels, LUKS state, scrub history, restic job and verify results, a snapshot browser, and the
disk utilities. That is a concern of its own, and it belongs beside a file manager rather than
inside a security suite. Airlock owns the security posture; this owns the disks.

The cost is real and is accepted rather than denied: **Airlock's Vault page still shows its
backup rows, so two windows now name the same restic jobs.** That is the duplication this plan
warned about. It is left standing because the alternative — editing Airlock in the same pass —
would have coupled two applications' release rhythms for a cosmetic win. Removing those rows
is a follow-up, not a blocker.

**2. "Rebuild Backrest's restore browser natively" — rejected here, and the rejection was
KEPT.** The Snapshots page does not reimplement a file browser. It lists snapshots, and
`disk-manager browse` mounts the repository read-only and hands it to Dolphin, which is
exactly what this plan recommended. What was rebuilt is Backrest's *place*, not its code:
one surface for browsing and restoring, without the web server, without the user-readable
credential, and without the blindness to everything outside restic's model.

**3. The polkit question — answered by not adding polkit.** This plan left it open: a narrow
rule for exactly these units, or the privileged path Airlock already uses. Answered the second
way. Every action opens a terminal and asks for a password, the same door `airlock apply` uses.

The reasoning: a polkit rule is a *standing* privilege — any process in the session able to
start those units, forever, with no prompt — bought to save one password entry on something
used a few times a month. The requirement this plan actually stated was that no button fail
silently, and a terminal satisfies it more completely than a rule would: it prints what it did,
it survives the window closing, and it works over ssh, which is when you most need to start a
backup by hand.

### The data plane, as built

```
disk-manager-collect.timer (root, 15 min)
  └─ smartctl -H -A -l selftest, btrfs scrub status, cryptsetup status, systemctl, df
       └─ /run/disk-manager/health.json   (world-readable, no secrets)
            └─ disk-manager overview --json   (user; overlays the live half, see below)
                 └─ Store.qml → six pages
```

Two deviations from the sketch further down, both deliberate:

- **A directory, not `/run/storage-health.json`.** There are two files now — the health
  snapshot and the snapshot-list cache — so they share one runtime directory.
- **The fifteen-minute file is not the whole truth, and must not be.** Anything an action in
  the window can change is re-read live on every poll instead: fill levels, whether the vault
  is mounted, and restic unit state. None of the three needs root. The first draft took mount
  state from the collected file, which meant unlocking the vault left the page saying "locked"
  for up to fifteen minutes — a button that looks broken is the same failure as a button that
  fails.

### What is owed

1. ~~A switch.~~ **Done.** Switched 2026-08-22; the collector runs every fifteen minutes and
   all four disks read correctly, which took a bug fix of its own to achieve.
2. ~~A restore through `browse`.~~ **Done 2026-08-22**, and it is a capability now rather
   than a one-off: `disk-manager restore-test` proves a repository end to end, including a
   read back through the mount, and writes its result where the collector can find it. That
   is the answer to the standard this subsystem holds — a rule enforced by remembering to
   run a script is a rule that eventually stops being enforced.
3. **Airlock's duplicated backup rows**, per the cost accepted above.
4. ~~The bar capsule's position.~~ **Gone 2026-08-29:** the capsule merged into the one
   System Settings gear with the other applications', so it has no position of its own.

## The question

**"Is my data okay?"** Nothing on this machine answers it in one place, and most of the
inputs do not exist at all.

| Signal | Source | Today |
|---|---|---|
| A backup ran, when, and whether it succeeded | systemd units | collected by `sec_backups`, on the Vault page |
| The cloud copy is not silently rotting | `restic-verify-*` timers | timers exist; **result surfaced nowhere** |
| A file rotted on the archive disk | `btrfs scrub` | **no scrub configured** |
| The spinning disk is failing | SMART | **smartd not enabled; nothing watches any disk** |
| The vault is unlocked and mounted | mount unit | vault not built yet |

One and a half of five. The gap is worth naming plainly: this config has an execve flight
recorder, a USB policy engine, an update quarantine pipeline and a scan sandbox, and
nothing at all watching whether the disks holding the data are healthy.

## Why not Backrest

Backrest is a restic wrapper, and a decent one. It covers row 1 and part of row 2. It
**structurally cannot** cover rows 3 to 5, because those are not restic's business: btrfs
checksums, SMART attributes and dm-crypt state are all outside the tool's model.

Three further reasons, in descending weight:

1. **It is the only reason a B2 credential must be user-readable.** `backrest.nix` chowns
   `restic/b2-env-ssd1` to the user so a user-level daemon can read it. Every other part of
   the backup layer runs as root and reads root-owned secrets. Removing Backrest removes
   that exception rather than managing it.
2. **It is an unauthenticated HTTP server on localhost.** Socket-activated and idle-exiting,
   which bounds the exposure, but any process that can reach loopback can drive it, and
   what it can drive is the restore path for every backup.
3. **It is a third-party Go application** in a config that otherwise builds its own tooling
   and pins what it does not.

Being fair to it: its snapshot browser and restore flow are genuinely good, and that is the
one real thing being given up. The next section is about not needing it.

## The replacement, split in two

The mistake would be rebuilding Backrest. Restore and monitoring are different problems and
only one of them is worth writing.

### Monitoring: build it

**Superseded 2026-08-17 — this recommended extending Airlock and the Disk Manager was built
instead. See "What was actually built" at the top; the paragraph below is the original
reasoning, kept because it is why the decision needed arguing.**

Extend **Airlock's existing Vault page**, rather than starting a new application.
The plumbing is already there: `suite.sh` has a `sec_backups()` collector, `VaultPage.qml`
renders it, `Store.qml` polls `airlock overview --json`, and the whole thing is a native
Quickshell window launched by `airlock gui`. This is an afternoon of collector plus a page,
not a project.

### Restore: do not build it

**`restic mount` exposes every snapshot as a read-only filesystem.** Browse it in Dolphin,
find the file from three weeks ago, copy it out. A file manager the operator already knows
beats any restore UI that would get written here, and the wrapper is a script rather than
an application.

What this costs, stated honestly: mounting a B2-backed repo fetches metadata on demand, so
the first browse into a large snapshot is slow, and the mount needs the repo password and
the bucket credentials in its environment. Acceptable for something used a few times a
year, and the slowness is restic's, not the UI's — Backrest pays it too.

**Amended 2026-09-15: there is nothing left to browse.** B2 was drained and both buckets
deleted (`2026-08-08_backup-encryption-plan.md`, the 2026-09-15 amendment), so
`disk-manager browse` and `disk-manager restore` now point at repositories that do not
exist and will fail at the mount. S2 of this plan — the restore path, proven on
2026-08-22 — is not merely unproven again, it has no subject. The collector's restic rows
answer for jobs that cannot run. **Everything else this plan built is unaffected and still
real:** SMART, fill levels, the vault's encryption and scrub state. Treat the backup half
of the Disk Manager as dead UI until a repository exists again, and read this document's
four collector bugs as the record of why a green row is not evidence.

## The two missing sensors

### btrfs scrub

`services.btrfs.autoScrub`, monthly, scoped to the vault mount. This is the step that turns
btrfs checksums from a property into information: a scrub reads every block, verifies every
checksum, and names the files that fail.

Scrub is sequential and read-only, so it is fine on SMR. It is also the only thing that will
ever tell you a file rotted, which is the entire reason btrfs was chosen over ext4 for that
disk.

### smartd

`services.smartd`, with a long self-test weekly and a short one daily. The WD Blue is the
only mechanical device in the machine and the only one with a failure mode that announces
itself in advance. Nothing watches it today.

Two decisions to make at build time rather than now:

- **Notification.** A dying disk should shout rather than wait to be looked at, so smartd's
  `wall` notification should be on in addition to the on-screen surface. Do **not** reach for
  `notifications.systembus-notify`: its own option documentation warns it lets any local
  user spam the session, and the application covers the same ground without that.
- **Which attributes matter.** Health status plus 5 (reallocated sectors), 187 (reported
  uncorrectable), 197 (pending sectors) and 198 (offline uncorrectable). A rising pending
  count is the useful early warning; overall health flipping to FAILED is the late one.

## How the data reaches the application, and why it matters

`smartctl` needs root. The application runs as the user. The obvious shape — have the page
shell out to `smartctl` on each poll — is wrong here for a reason `suite.sh` already
documents at length: this machine runs an execve flight recorder, every spawned process is
an audit record, and Airlock's own collectors were once a top continuous noise source
(measured at 437 execs per snapshot, since cut to ~180).

So: **a root-run collector timer writes a small JSON status file; the application reads the
file.** One periodic process instead of one process per poll per signal, no privilege in the
UI, no polkit, and it composes with the existing `--only` fast-tier polling.

```
storage-health.timer (root, ~15 min)
  └─ smartctl -H -A, btrfs scrub status, dm-crypt/mount state
       └─ /run/storage-health.json   (world-readable, no secrets)
            └─ suite.sh  sec_storage()   →  airlock overview --json
                 └─ VaultPage.qml
```

Nothing in that file is sensitive: device model, health verdict, a few counters, a scrub
timestamp and error count. Serials are already visible to any local user via `lsblk`.

### Where the scrub record lives, and why it is not in this directory

**`/var/lib/disk-manager/scrub-history.jsonl`, appended by the collector, read with
`disk-manager scrubs`.** One line per completed scrub. It is the only state this application
keeps across a reboot, and it exists because every other place the result went forgets it:
btrfs keeps just the last run in a root-only status file, the snapshot above is in `/run`,
and this machine's journal holds barely a day against a 3.9G cap and audit volume. Twelve
scrubs a year, each unanswerable within a day of finishing.

**It deliberately does not get copied into `outputs/<date>/` beside the restore test.** That
directory, and `security/outputs/` and `color-management/measurements/` before it, is for a
*run of an investigation* — a corpus scanned once, a display measured once, a gate proven
once — where the evidence is the point and there will not be another exactly like it. A
monthly health check is the opposite: permanent, recurring, and already recorded by the thing
that runs it. Mirroring one month of it into git would state the same fact in two places,
which is how one of them goes stale, and would beg the question of every month afterward.

The scrub is scoped to whatever activates it, and what activates it is disk-manager. This
subsystem names where the record lives; it does not keep a second copy.

**The one thing that is still wrong with that.** `/var/lib` is in no backup — `ssd1` covers
`/home/simmeringc` and `/srv/immich` and nothing else. So a record built to be durable
survives a reboot and not a disk loss, and specifically not the Phase 3 reinstall, which is a
deliberate wipe of exactly that disk. The same is true of
`/var/lib/nixos-manager/subjects.tsv`, which exists to outlive history rewrites and would not
outlive a reinstall. Adding those paths to the `ssd1` job is the fix and is not yet done.

_Amended 2026-09-04: still not done, and the 2026-09-03 root reinstall proved the point.
`/var/lib/disk-manager` came back empty, so the scrub history and every restore-test
artifact are gone and `outputs/2026-08-22/SUMMARY.md` is the only record of that run;
`subjects.tsv` was carried back by hand. Restic is off by decision now, so the paths are in
no job either way._

## What the page should show

Per repository: last run, result, age, and the last verify outcome. Per disk: model, SMART
verdict, the four attributes above, and for the vault its scrub date, error count, and
whether it is currently unlocked and mounted.

The design rule the existing applications already follow applies here too: **a feature that is
switched off must read as "off", never as an error.** The vault does not exist yet, restic
is scaffolded-disabled, and both states must render as absent rather than red.

## Actions, and the one thing that blocks them

"Run a backup now" and "scrub now" are the two buttons worth having. Both start **system**
units from an unprivileged session, which goes through polkit — a prompt at best, a silent
denial at worst. The old backup-status bar plugin recorded this as the reason it had no
click-to-run action (that file is gone from the tree).

Decide at S1 whether to add a narrow polkit rule for exactly these units, or to route them
through the privileged path Airlock already uses for `apply`. Do not add buttons that
silently fail; a button that does nothing is worse than no button.

## Phases

**S0 (sensors) — LANDED 2026-08-17.** `services.smartd` ships with
`modules/features/storage/disk-manager/`, short test nightly and long test weekly,
with `wall` notifications. `services.btrfs.autoScrub` was already declared by
`services/media-vault.nix`, scoped to that mount, and is deliberately NOT restated here: an
unscoped second copy would start scrubbing the root disk once it becomes btrfs at Phase 3.
The collector timer and its JSON exist. **Verified 2026-08-22**: switched, the collector's
file reads correctly for all four disks, and smartd's scheduled short and long self-tests
have both completed on the vault drive without error. The vault disk only appeared in that
file at all after the `power_mode` fix described in the status block above.

**S1 (surface) — LANDED 2026-08-17, in a different place than written.** Not `sec_storage()`
in `suite.sh` and not an Airlock page: a separate application, for the reasons at the top.
The polkit question was settled here as promised, and the answer was no polkit.

**S2 (restore path) — DONE 2026-08-22.** The `restic mount` wrapper exists as
`disk-manager browse`: it mounts the repository read-only, opens it in Dolphin, and unmounts
on Ctrl+C. Files have now been read back through that mount on both repositories, and 203
sampled files restored and matched by sha256 against their live originals
(`2026-08-22_restore-test.md`). The rule was not bent:
S2 was held open for five days precisely because nothing had been restored through it, and
when the test finally ran it found that `disk-manager restore` could not restore 960 files
at all. Holding the phase open is what caught that.

**S3 (retire Backrest) — LANDED 2026-08-17 (commit 1214768), OUT OF ORDER.** The module is
deleted rather than toggled off, along with its host toggle and the `restic/password` and
`restic/b2-env-ssd1` owner overrides that existed only for it. `backrest-proxy.socket` came
off `SUITE_USER_UNITS` and out of the `sec_backups` payload; the Vault page lost its
dashboard row and button; the bar widget's click now opens `airlock gui`.

**On the ordering, which this violated deliberately.** The rule below said S3 comes last and
only after S2 has restored a real file. S3 ran first, before S2 exists at all. The
justification is narrow and does not generalize: **there was no backup yet.** Backrest was
removed at 14:23 and the first repository was not created until 15:55, so there were no
snapshots to browse and no restore path to preserve. Nothing was given up because nothing
existed. `restic restore` and `restic mount` were always the underlying mechanism; Backrest
was a face on them.

What brought it forward was finding that Backrest's chown had made the repo password and a
B2 key readable by the user account — for a daemon whose service and socket were both
inactive. That was a live exposure with a one-line fix, weighed against a rule protecting a
capability that did not yet exist.

**S2 is therefore still owed, and is now the last unbuilt piece of the restore story.**

**Ordering is load-bearing: S3 comes last, and only after S2 has been proven.** Removing
the working restore tool before the replacement has restored something is exactly the kind
of gap this whole subsystem exists to avoid. Read the exception above as what it is: it
held only because the window was empty, and it will not hold again.

## What this closes

- The unauthenticated localhost web server.
- The one user-readable B2 credential, and with it the last exception to "backup secrets
  are root-only".
- Two disks that nothing is currently watching, one of them the SMR drive that will hold
  the archive.
- The verify timers' results, which run monthly today and are seen by nobody.

## Alternatives considered and rejected

- **Keep Backrest and add a separate disk-health view.** Two surfaces answering one
  question, and the credential exception survives. The whole value here is one place.
- **Shell out to `smartctl` from the application.** Simpler, and it fights the stated
  and measured cost budget. See the collector shape above.
- **A separate application beside Airlock.** A second window, a second launcher, a second
  thing to keep alive. Airlock already has a Vault page and a data plane; this is a
  section, not a program. — **Overridden 2026-08-17. It is a program.** The objection was
  right about cost and wrong about scope: what got built covers every disk in the machine,
  not a backup panel. The second window and second launcher are real and were paid.
- **Rebuild Backrest's restore browser natively.** The expensive half, and the half where a
  custom UI loses to Dolphin over a `restic mount`. — **Still rejected, and honoured.** The
  Snapshots page lists snapshots and hands the mount to Dolphin; it draws no file browser.
