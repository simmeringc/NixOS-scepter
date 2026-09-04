# 2026-08-29_logging-status.md: what this machine records about itself

_Living document, first written 2026-08-29. **Read this first for anything about
logging.** It carries the current state of every record this machine keeps: which streams
exist, what each one can and cannot answer, where they are kept, how long they survive,
and what is missing. The deep design of retention lives in
`2026-08-25_log-retention-plan.md` beside this file; this is the running summary that
points at it. Update in place; the update log at the end records each change._

## The streams, and why there is more than one

Five recorders, watching different things at different depths. None is a superset of
another, which is why all of them are kept.

| Stream | Answers | Depth | Voluntary? |
|---|---|---|---|
| **journal** (journald) | "what happened, and what broke" | what programs *say* about themselves | yes: a program logs only what its author chose to log |
| **audit** (auditd → LAUREL) | "what actually ran, and who started it" | kernel-level facts about execution and watched files | no: the kernel records regardless of the program's wishes |
| **network** (conntrack) | "what did this machine connect to" | kernel connection table | no |
| **connect** (eBPF probe) | "which program connected where, the instant it happened" | kernel connect/accept, with program, destination and confined-app tag | no |
| **attribution** (socket table, 60s) | "what is open right now, and who owns it" | per-socket owner; the backstop for connections that predate a restart | no |

The distinction that matters for security: a program controls its own journal entries and
can simply stay silent, but it does not control the kernel's record that it executed. That
is why the audit stream is the one that answered the 2026-08-24 breach sweep. The reverse
is equally true: audit never sees *inside* a running program, so a failed sync or a disk
error is journal-only. Neither replaces the other.

**The overlap is already handled.** journald keeps its own fragmented copy of the audit
stream; the archiver deliberately takes only non-audit transports, so each fact is stored
once, in whichever recorder holds the better version.

## Where each stream lives, and how long it survives

- **Live window (SSD).** journald under its own cap (~4 GB); LAUREL at
  `/var/log/laurel/`, 256 MB per file, 256 generations since 2026-09-02 (64 GB, about two
  weeks at the measured busy rate — sized as retention again, because the archive is
  local only; the reasoning lives on the option in `auditd.nix` and the host comment
  beside the value); both network streams at
  `/var/log/network/` (0750, root-only: they carry every address this machine talks
  to), same rotation shape on purpose so the archiver treats all of them uniformly.
- **Archive (root SSD, local only).** `log-archive` compresses each *completed* day of all
  five streams to one file per day at `~/nixos-logs` on the root SSD (`audit/`, `journal/`,
  and the three network streams grouped as `network/{flows,attribution,connect}/` since
  2026-09-04; the archive moved to the SSD 2026-09-03; the
  days before the move stay on the vault under `nixos-files/nixos-logs/`). Restic is off by
  decision, so nothing leaves the machine: the record is as long as the SSD holds it, and
  it has no off-machine copy.
- **The rule that produced this design:** the live window only has to outlast the nightly
  archiver. Long retention is the archive's job, not the SSD's.

## Verified state (2026-08-29)

Checked directly on the running system, with root, after an earlier pass misread
permission-denied output as absence:

- **auditd: running, rules loaded.** Every `execve`, kernel module load, and the
  persistence watches (cron, autostart, `~/.local/bin`, `~/.bashrc`, user systemd units).
- **LAUREL: alive and recording.** 215 MB current file, 113 rotated files back to
  2026-08-24. Healthy.
- **Network: had no record anywhere, now recorded.** No audit rule covers sockets
  (deliberate: the stock ruleset that logs every socket was rejected for volume, and the
  raw auditd log had already reached 98.7 GB once). OpenSnitch watches every connection
  but keeps its history **in the GUI**, which log-only mode never starts, so those events
  are discarded as they occur; `/var/lib/opensnitch` holds rules only, no database. The
  two new streams below close that gap.

**Method note, worth keeping:** commands needing root return empty rather than failing
when run without it, which reads exactly like "nothing is there". Only `nixos-rebuild` is
passwordless here. Verify privileged state with real root, and prefer verifying by
*effect* (does the file grow?) over reading config, which is the lesson this subsystem
already learned when a rebuild silently failed to reconfigure two daemons.

## What the network work settled (2026-08-29, all live)

**Measured, not estimated:** 840 connections/hour, 54.9 MB/day raw, **3.9 MB/day
compressed** (14.2x), **1.38 GB/year**. Against the audit stream's 26 GB/year on a vault
sized for decades, network recording costs about 5% of what this machine already keeps.

**Nothing is filtered, and the reasoning is worth keeping** because it was got wrong
first. Successive revisions dropped DNS, then loopback and LAN/multicast, each argued as
"value, not volume". The argument does not hold: if the objection is value, the fix is
filtering at READ time, which is reversible, not at RECORD time, which is permanent. Each
filter was a question made permanently unanswerable, and the dropped categories carried
real signal — LAN traffic is how a pivot to another device on the network looks, loopback
is how one compromised local service talking to another looks. The house rule is now
explicit: **capture canonically, filter when reading**, which is what audit and journal
already do.

**Attribution works, host and box, by two mechanisms with different jobs.**

- **The eBPF probe is primary.** The kernel reports each connect and accept as it happens,
  with the program, both addresses and ports, and the confined app that owns it. Nothing
  can open and close unseen. Proven against traffic generated from *inside* Obsidian's
  sandbox: the probe recorded both halves of each connection — the app's own socket on the
  sandbox's private address tagged `app=obsidian`, and pasta's matching connection out to
  the real internet. So a boxed app's traffic is traceable from the app to what actually
  left the machine.
- **The sampler is the backstop, now at 60s.** It reads the socket table, so it sees
  connections that were ALREADY OPEN when it started — the one thing the probe
  structurally cannot do, and what a service restart (a rebuild, a crash) would otherwise
  lose forever. It also cross-checks that the probe is still recording. Verified live at
  51 of 51 sockets named.

**Measured cost of that split** (the reason the sampler slowed rather than being deleted):
the 2s sampler burned 118 CPU-seconds/hour, 3.3% of one core, walking every process's file
table whether anything had happened or not. The probe costs 7.4 CPU-seconds/hour because
it only works when a connection is actually made. At 60s the sampler drops to roughly 4,
on par with the probe, and keeps its coverage.

**All streams archive nightly.** The archiver's audit-only bucketing generalised; the
network streams rotate like LAUREL and differ only in how a line carries its day.

### The debugging lesson, recorded so it is not relearned

Attribution first shipped naming 8 of 42 sockets, and **four consecutive theories about
why were wrong** (missing ambient capabilities, `PrivateTmp`, the `ss` binary, the dedupe
key). Each was reasoned about from outside the unit, and each left the named count at
exactly 8 — an invariance that was itself the signal to stop theorising. What settled it
in minutes was making the collector report from inside itself.

The actual cause: `ss` maps a socket to its process by reading `/proc/<pid>/fd`, a 0500
directory owned by that process's user. Root walks past that by DAC override, but the
unit's restricted `CapabilityBoundingSet` dropped `CAP_DAC_READ_SEARCH`, so it could read
only root's own processes — which is exactly what the symptom showed, naming the
root-owned daemons and nothing of the user's. A test that seemed to exonerate the
environment was itself flawed: it granted ambient capabilities without applying the
bounding set, so root kept everything.

Two real bugs surfaced during that hunt and both are fixed: the dedupe key froze a
socket's first, unattributed sighting forever (it now upgrades when a socket becomes
named), and the box detector read the pid pasta is given — the *launcher*, which runs on
the host and carries the host's `WAYLAND_DISPLAY`, so it could never name a box.

**The permanent guard:** the collector logs `attribution coverage: N/M sockets named` at
startup. Silent attribution failure reads like a quiet network; a coverage number reads
like a defect.

## The network stream: what was built, and the open question

`modules/features/security/network-log/` adds the two network streams.

- **Source is conntrack**, the kernel's own connection table. It sees every process
  without a per-app agent, and it is indifferent to a confined app's traffic being proxied
  by pasta. Rejected alternatives: firewall LOG targets emit per-*packet*, orders of
  magnitude more volume for the same information; OpenSnitch has the best attribution but
  no headless store, so it stays the live **gate** while this is the **record**.
- **Shape matches LAUREL** (size-based rotation, its own directory, 0750) so `log-archive`
  can carry it as a third source without special-casing.
- **`network-log-measure` remains available** and is how the rate above was established.
  Recording was deliberately held off until that number existed, because this repo has
  already had one unbounded recorder grow toward filling the root filesystem. Re-run it
  when the workload changes; the measurement is the gate, not a one-off.

**The sampling gap is closed.** It was real: the socket table read every 2 seconds could
not see a connection that opened and closed between samples, which is the shape a beacon
uses. The eBPF probe closes it by firing at connect time. Verified on this kernel (6.18,
BTF present) against deliberately sub-second connections, all captured, and against
traffic from inside a sandbox, correctly tagged.

**What the probe cannot do, and why the sampler stays.** It only sees connections MADE
while it is running. Anything already established when it starts is invisible to it
forever, so a service restart — a rebuild, a crash, a kernel update — leaves a hole the
probe can never fill. The sampler reads current state, so it covers exactly that. Two
collectors with different blind spots, neither redundant.

## Why containment made this urgent

The application door isolates each confined app's network (pasta), which closed a real
hole but cost per-app attribution in OpenSnitch: a boxed app's traffic now appears to come
from the proxy. The containment model's Rule 2 says a security change may never blind the
log pipeline, so restoring that attribution is owed work, tracked in
`../containment/2026-08-29_containment-status.md`. The host-wide stream here is the first
half; per-box capture is the second.

## Next, in order

Items 1-4 of the original list are **done and live** (measured, recording unfiltered,
attributed host and box, archiving nightly). What remains:

1. **Confirm the first archived day on the SSD.** The archive moved to `~/nixos-logs` on
   2026-09-03; the first post-reinstall day is due at the 2026-09-04 03:01 run. Verify by
   effect that the five streams land there, rather than trusting that the parsers are
   right. (The vault-era version of this check passed 2026-08-30.)
2. **Decide OpenSnitch's role.** It stays the live *gate* (it can block and prompt, which
   neither recorder does), but its decisions still live in a GUI history that log-only
   mode never starts, so they are discarded. Getting those decisions into the durable
   stream is the remaining gap for unconfined traffic.
3. ~~**Short-lived connections.** Attribution samples every 2s, so a connection that opens
   and closes between samples is recorded as a flow but never attributed. That is a floor
   on coverage and exactly the shape a beacon uses; an eBPF per-connect probe is the fix
   when it is worth the dependency.~~ Done the same day: the eBPF probe is the primary
   recorder (above) and the sampler is the 60s backstop.
4. **A both-halves-landed check** for the archive. The journal archive deliberately skips
   its duplicate copy of the audit stream, which is only safe while the audit half keeps
   working: if audit archiving failed silently while journal archiving continued, that
   category would be lost entirely. The two are a matched pair and nothing watches them.

## Update log

- **2026-08-29** — First written. Records the stream model and the verified state of
  each; documents that network activity had no durable record at all and why (OpenSnitch's
  history is GUI-resident, audit deliberately excludes sockets). The `network-log` module
  landed the same day with recording off pending measurement. Logging records gathered
  into this `logging/` directory, with the retention plan moved here from `plans/`.
- **2026-08-29 (later)** — Network recording measured (840 conn/hr, 1.38 GB/year), turned
  on **unfiltered** after the filter-at-record-time reasoning was rejected, attributed to
  the owning process for host and confined apps alike, and wired into the nightly archive.
  Records the debugging lesson from attribution's silent failure and the coverage guard
  added to prevent a repeat.
- **2026-08-29 (end of session)** — Confined apps now launch as transient systemd user
  services, so what happens inside a box reaches the journal: the app's own output and its
  filtered bus calls, tagged `confined-<name>` and archived by the existing nightly job.
  The cgroup doubles as the box's identity for audit correlation. Also: eBPF connect-time
  probe added, closing the
  short-connection blind spot; proven to see inside sandboxes (both the app's socket and
  its proxy's onward connection). The sampler stayed but slowed 2s -> 60s once measurement
  showed it cost 16x the probe's CPU for a narrower job; it is now the backstop for
  connections that predate a restart. Five streams.
- **2026-08-30** — The LAUREL live window became headroom instead of retention:
  generations 112 -> 56 (~28 GB -> ~14 GB), safe because the vault archive was verified
  landing and readable (`security-manager logs`), so everything through yesterday exists
  compressed regardless of the SSD window. The 85 rotations already covered by archived
  days were deleted, reclaiming ~20 GB; 28 was tried first and raised to 56 the same day
  for storm-and-vault-outage slack over the unarchived tail of today. Occasion: the
  Security section of the new System Settings window had been grepping every rotation
  (27 GB) per collect on an 8s poll — fixed by caching needles from immutable rotations
  and grepping only the live file (~0.1s), with audit moved to the 45s refresh. The
  execve re-measure the retention plan demands came back 107k/hour against the 51k
  baseline, attributable to three interactive agent sessions plus the diagnostics
  themselves; resting rate stands. Config went live the way this directory's plan says
  it must — a kill and dispatcher respawn after the switch, never a rebuild alone —
  with one correction earned on the way: laurel ignored SIGTERM this time, so the
  runbook line is now `pkill -x -e -KILL laurel` (the plan carries the details).
- **2026-09-04** — Corrections: five recorders in the opening line (the table already had
  five rows); LAUREL 256 generations since 2026-09-02; the archive is `~/nixos-logs` on the
  root SSD since 2026-09-03, local only with restic off; Next 1 retargeted to the SSD and
  Next 3 struck as done by the probe.
