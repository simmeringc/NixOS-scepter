# 2026-08-16_storage-health-plan.md: knowing the data is okay

_Snapshot: 2026-08-16. Status: **S3 LANDED 2026-08-17, out of order; S0 to S2 still
PLANNED.** Backrest is gone (commit 44b9824) and the reasoning for taking it early is at S3
below. The two sensors this plan exists to add — btrfs scrub and smartd — still do not
exist, and neither does the restore path that was supposed to precede the retirement.
Depends on the vault (`2026-08-16_media-vault-plan.md`) for the scrub half, but the SMART
half stands alone. Next action: S0, still independent of everything else, then S2, which is
now the last unbuilt piece of the restore story._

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

Extend the **Airlock console's existing Vault page**, rather than starting an application.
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
  `wall` notification should be on in addition to the console surface. Do **not** reach for
  `notifications.systembus-notify`: its own option documentation warns it lets any local
  user spam the session, and the console covers the same ground without that.
- **Which attributes matter.** Health status plus 5 (reallocated sectors), 187 (reported
  uncorrectable), 197 (pending sectors) and 198 (offline uncorrectable). A rising pending
  count is the useful early warning; overall health flipping to FAILED is the late one.

## How the data reaches the console, and why it matters

`smartctl` needs root. The console runs as the user. The obvious shape — have the page
shell out to `smartctl` on each poll — is wrong here for a reason `suite.sh` already
documents at length: this machine runs an execve flight recorder, every spawned process is
an audit record, and the console's own collectors were once a top continuous noise source
(measured at 437 execs per snapshot, since cut to ~180).

So: **a root-run collector timer writes a small JSON status file; the console reads the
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

## What the page should show

Per repository: last run, result, age, and the last verify outcome. Per disk: model, SMART
verdict, the four attributes above, and for the vault its scrub date, error count, and
whether it is currently unlocked and mounted.

The design rule the existing console already follows applies here too: **a feature that is
switched off must read as "off", never as an error.** The vault does not exist yet, restic
is scaffolded-disabled, and both states must render as absent rather than red.

## Actions, and the one thing that blocks them

"Run a backup now" and "scrub now" are the two buttons worth having. Both start **system**
units from an unprivileged session, which goes through polkit — a prompt at best, a silent
denial at worst. `backup-status/plugin/Main.qml` already records this as the reason it has
no click-to-run action.

Decide at S1 whether to add a narrow polkit rule for exactly these units, or to route them
through the privileged path Airlock already uses for `apply`. Do not add buttons that
silently fail; a button that does nothing is worse than no button.

## Phases

**S0 (sensors, independent of everything):** enable `services.smartd` and, once the vault
exists, `services.btrfs.autoScrub`. Write the collector timer and its JSON. Verify by
reading the file and by forcing a short self-test. Worth doing first because it is the half
that closes a real gap rather than moving a UI around.

**S1 (surface):** `sec_storage()` in `suite.sh` plus the Vault page rendering. Settle the
polkit question here.

**S2 (restore path):** a `restic mount` wrapper, and then **actually restore a file through
it**. Same rule as the rest of this subsystem: it is not a restore path until a restore has
succeeded.

**S3 (retire Backrest) — LANDED 2026-08-17 (commit 44b9824), OUT OF ORDER.** The module is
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
- **Rebuild Backrest's restore browser natively.** The expensive half, and the half where a
  custom UI loses to Dolphin over a `restic mount`. Snapshot browsing is a filesystem
  problem that already has a good answer.
- **Shell out to `smartctl` from the console.** Simpler, and it fights the console's stated
  and measured cost budget. See the collector shape above.
- **A separate application beside Airlock.** A second window, a second launcher, a second
  thing to keep alive. The console already has a Vault page and a data plane; this is a
  section, not a program.
