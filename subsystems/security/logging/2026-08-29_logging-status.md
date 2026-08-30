# 2026-08-29_logging-status.md: what this machine records about itself

_Living document, first written 2026-08-29. **Read this first for anything about
logging.** It carries the current state of every record this machine keeps: which streams
exist, what each one can and cannot answer, where they are kept, how long they survive,
and what is missing. The deep design of retention lives in
`2026-08-25_log-retention-plan.md` beside this file; this is the running summary that
points at it. Update in place; the update log at the end records each change._

## The streams, and why there is more than one

Three recorders, watching different things at different depths. None is a superset of
another, which is why all of them are kept.

| Stream | Answers | Depth | Voluntary? |
|---|---|---|---|
| **journal** (journald) | "what happened, and what broke" | what programs *say* about themselves | yes: a program logs only what its author chose to log |
| **audit** (auditd → LAUREL) | "what actually ran, and who started it" | kernel-level facts about execution and watched files | no: the kernel records regardless of the program's wishes |
| **network** (this machine's gap until 2026-08-29) | "what did this machine connect to" | kernel connection table | no |

The distinction that matters for security: a program controls its own journal entries and
can simply stay silent, but it does not control the kernel's record that it executed. That
is why the audit stream is the one that answered the 2026-08-24 breach sweep. The reverse
is equally true: audit never sees *inside* a running program, so a failed sync or a disk
error is journal-only. Neither replaces the other.

**The overlap is already handled.** journald keeps its own fragmented copy of the audit
stream; the archiver deliberately takes only non-audit transports, so each fact is stored
once, in whichever recorder holds the better version.

## Where each stream lives, and how long it survives

- **Live window (SSD).** journald under its own cap; LAUREL at `/var/log/laurel/`, 256 MB
  per file, rotating; the network stream (when enabled) at `/var/log/network/`, same shape
  on purpose so the archiver treats it uniformly.
- **Archive (vault, then B2).** `log-archive` compresses each *completed* day of LAUREL
  and non-audit journal to one file per day on the vault, where the append-only hdd1
  restic job carries it off-machine. That is what turns a days-long window into a
  decades-long one.
- **The rule that produced this design:** the live window only has to outlast the nightly
  archiver. Long retention is the archive's job, not the SSD's.

## Verified state (2026-08-29)

Checked directly on the running system, with root, after an earlier pass misread
permission-denied output as absence:

- **auditd: running, rules loaded.** Every `execve`, kernel module load, and the
  persistence watches (cron, autostart, `~/.local/bin`, `~/.bashrc`, user systemd units).
- **LAUREL: alive and recording.** 215 MB current file, 113 rotated files back to
  2026-08-24. Healthy.
- **Network: no record anywhere.** No audit rule covers sockets (deliberate: the stock
  ruleset that logs every socket was rejected for volume, and the raw auditd log had
  already reached 98.7 GB once). OpenSnitch watches every connection but keeps its history
  **in the GUI**, which log-only mode never starts, so those events are discarded as they
  occur. `/var/lib/opensnitch` holds rules only, no database.

**Method note, worth keeping:** commands needing root return empty rather than failing
when run without it, which reads exactly like "nothing is there". Only `nixos-rebuild` is
passwordless here. Verify privileged state with real root, and prefer verifying by
*effect* (does the file grow?) over reading config, which is the lesson this subsystem
already learned when a rebuild silently failed to reconfigure two daemons.

## The network stream: what was built, and the open question

`modules/features/security/network-log/` adds the third stream.

- **Source is conntrack**, the kernel's own connection table. It sees every process
  without a per-app agent, and it is indifferent to a confined app's traffic being proxied
  by pasta. Rejected alternatives: firewall LOG targets emit per-*packet*, orders of
  magnitude more volume for the same information; OpenSnitch has the best attribution but
  no headless store, so it stays the live **gate** while this is the **record**.
- **Shape matches LAUREL** (size-based rotation, its own directory, 0750) so `log-archive`
  can carry it as a third source without special-casing.
- **`network-log-measure` exists precisely because volume is unknown.** It samples for a
  bounded window and reports connections/hour, raw and compressed daily volume, and the
  projected yearly cost. Recording stays **off** until that number is read: this repo has
  already had one unbounded recorder quietly grow toward filling the root filesystem, and
  the measurement is the gate that prevents a second.

**Known gap, deliberate for now: no process attribution.** conntrack reports addresses and
ports, not which program opened the flow. Per-app attribution for confined apps will come
from each box's own pasta instance; host-wide attribution needs OpenSnitch's stream or an
eBPF probe. Recording the flows is still strictly better than the nothing that existed
before, and attribution is an additive follow-up rather than a redesign.

## Why containment made this urgent

The application door isolates each confined app's network (pasta), which closed a real
hole but cost per-app attribution in OpenSnitch: a boxed app's traffic now appears to come
from the proxy. The containment model's Rule 2 says a security change may never blind the
log pipeline, so restoring that attribution is owed work, tracked in
`../containment/2026-08-29_containment-status.md`. The host-wide stream here is the first
half; per-box capture is the second.

## Next, in order

1. **Run `network-log-measure`** (needs root) and record the numbers here. Everything
   below depends on that rate.
2. **Enable recording** with retention sized from the measurement, and verify by effect
   that the file grows and rotates.
3. **Teach `log-archive` the third source**, so the network stream reaches the vault
   beside audit and journal.
4. **Per-box network capture** from each app's pasta instance, restoring per-app
   attribution for confined apps.
5. **Decide OpenSnitch's role**: it remains the live gate, and its decisions should land
   in a durable stream rather than a GUI-only history.

## Update log

- **2026-08-29** — First written. Records the three-stream model and the verified state of
  each; documents that network activity had no durable record at all and why (OpenSnitch's
  history is GUI-resident, audit deliberately excludes sockets). The `network-log` module
  landed the same day with recording off pending measurement. Logging records gathered
  into this `logging/` directory, with the retention plan moved here from `plans/`.
