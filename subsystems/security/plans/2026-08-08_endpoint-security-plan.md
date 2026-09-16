# 2026-08-08_endpoint-security-plan.md: endpoint security plan

_Snapshot: 2026-08-08. Status: **Phases 1-5 LIVE since 2026-08-23** (opensnitchd, auditd
with LAUREL, usbguard, osqueryd, `nix-store-verify.timer`, `dotfile-drift-check.timer`
and the privacy indicator all active); Phase 0 happened (delete-less B2 keys) and is now
moot, B2 having been drained and deleted on 2026-09-15, and restic
is off by decision since the 2026-09-02 parking. The one remainder is usbguard still in
`observe`. Original status: Phases 1-5 IMPLEMENTED and building green in safe starting
states (not yet `switch`-activated; see Execution phases for the runbook). Phase 0 pending
B2; privacy dot + soak steps outstanding. Part 1 of the security plan;
Part 2 (`2026-08-08_os-update-security-plan.md`) is the update lifecycle, Part 3
(`2026-08-11_ingest-security-plan.md`) is the data lifecycle, and Part 4
(`2026-08-16_app-sandboxing-plan.md`) is application confinement. **Part 4 revisits this
document's `user ≈ root` acceptance:** that reasoning holds for privilege and not for
applications, since SSH keys, the sops age key and the password database are all
readable without root. Companion to
`../../storage/2026-08-08_backup-encryption-plan.md` (which it amends in one place, see Layer 1).
Research current as of this date; sources at the bottom._

_**Posture note, resolved 2026-09-03:** the age key that unlocks the backup credentials sat
in plaintext on an unencrypted root disk. Encrypting the root is what closed it: the root
is LUKS2 since the 2026-09-03 reinstall (step 5 of `backlog/2026-08-19_staged-rollout.md`,
which carries the finding in full). The key file itself is still mode 644; that is being
fixed._

## Verdict first

Is endpoint security software even necessary on this machine? Mostly no, and that is
a research result, not a shrug. The 2024-2026 incident record contains zero documented
ransomware cases on Linux desktops (servers and ESXi, yes; desktops, none). Google's
zero-day tracking shows browser exploitation targeting Windows, Android, and macOS;
desktop Linux never appears. Classic antivirus would have caught none of the year's
real incidents and is itself attack surface.

What the record actually shows, repeatedly and at worm scale, is the **developer
supply chain**: malicious npm and PyPI packages, hijacked AUR packages, poisoned
VS Code extensions, compromised GitHub Actions. The attack that hits a machine like
this one arrives as `npm install`, runs as you, and steals tokens and SSH keys. It
does not announce itself by encrypting your disk.

So the plan spends effort where the incidents are: recovery nobody can delete,
attack-surface reduction that costs nothing, outbound visibility (the LuLu itch),
package hygiene, and lightweight persistence detection. Nothing here touches SMT,
CPU mitigations, or the kernel choice. Total performance budget: about zero.

## The threat model, from the incident record

What documented attacks on Linux dev machines looked like, 2024-2026:

| Vector | Incidents |
|---|---|
| npm | Shai-Hulud worm (Sep 2025): self-replicating, stole npm/GitHub/cloud creds via TruffleHog, republished itself through victims' packages. Second wave (Nov 2025): ~500+ packages, hit Zapier/PostHog/Postman, wiped home dirs as a dead-man switch. Worm source released 2026, spawning copycats. Also chalk/debug takeover (Sep 2025, ~2B weekly downloads). |
| PyPI | litellm/telnyx takeover (Apr 2026): install-time credential harvester, 119k downloads in 2.5 hours. |
| AUR | CHAOS RAT in fake browser packages (Jul 2025); 400+ orphaned packages taken over with rootkit + infostealer payloads (Jun 2026). |
| Editor extensions | GlassWorm on OpenVSX (Oct 2025): self-propagating, invisible-Unicode code hiding, 35k+ installs. |
| CI | tj-actions/changed-files (Mar 2025): version tags rewritten, CI secrets dumped to public logs. |
| Distro toolchain | xz backdoor (2024): two years of maintainer capture; never reached a stable distro. |

What does **not** appear anywhere in the record: ransomware on a Linux desktop,
drive-by browser compromise of desktop Linux, or a virus a signature scanner would
have caught. The threat is credential and token theft through code you asked your
package manager to run.

**On the record, a local fact:** this box grants `simmeringc` passwordless
`nixos-rebuild` (deliberate: the agent workflow depends on it). That means
user-level compromise is effectively root: malware running as the user can rebuild
the system. Accepted trade-off, restated here so nobody mistakes any layer below for
containment of a root attacker. The posture is prevention and recovery, not
containment.

_Amended 2026-08-16: that trade-off is reopened, on new grounds rather than a change of
mind._ The reasoning above still holds against the threat this plan names. A password
prompt does not contain that attacker: `~/nixos` is user-writable, so malware could
edit a module and wait for the next rebuild. NOPASSWD is not what makes user ≈ root
here; wheel membership plus a user-writable config is.

What is new is that this box now runs coding agents with broad tool access, daily, as
`simmeringc`. Prompt injection makes untrusted input a code path: an agent reads a web
page, a repository, or a corpus document, and the text it read becomes instructions.
That is a different shape from a malicious postinstall. An injected agent does not
wait, keylog, or phish. It runs the command, and either succeeds or fails. Against that
one attacker the password is a real boundary, because it forces a plant-and-wait
through a git-tracked file that a human reviews before pushing.

**DECISION PENDING, no code change yet.** Removing the rule costs a password a few
times per session (sudo caches for five minutes) and ends unattended agent rebuilds:
system changes become something the operator approves by typing rather than reads about
afterward. It touches `base/users.nix`, the README's ground-truth table (which currently
says the rule "must stay"), its conventions and commands, and the Part 3 reasoning in
`2026-08-11_ingest-security-plan.md` that assumes only `nixos-rebuild` is NOPASSWD.
Airlock is unaffected, checked: its weekly timer runs `pull`, which builds without
switching, and `apply` and `rollback` are already interactive.

## Principles

1. **Recovery beats detection.** An undeletable offsite backup defeats ransomware
   outright; a detector at best tells you sooner. Every source consulted lands here.
2. **Visibility, not enforcement.** Linux has no app identity or code signing, so an
   outbound firewall keys on executable paths. Once curl or the browser is allowed,
   malware can exfiltrate through them. Useful as awareness, never as a boundary.
3. **Zero performance budget.** No hardened kernel, no SMT off, no allocator swaps,
   no always-on scanner. Every adopted item is free or near-free, itemized below.
4. **Declarative or it does not exist.** Everything lands as `my.security.*` feature
   modules per the house paradigm.
5. **FOSS only.** This rules out the new closed-daemon Little Snitch for Linux
   (noted below), commercial EDR, and anything SaaS.

## Layer 1: recovery, the actual ransomware answer (amends the backup plan)

The backup plan's table claims "ransomware: restic append-only history; today cannot
destroy last Tuesday." **As implemented, that line is not yet true**: the landed
restic module runs `prune` after every backup, and prune needs a delete-capable B2
key sitting on this machine. Malware with that key deletes the history too. The fix
is settled practice and lands at exactly the right moment, because the B2 account and
keys (backup plan Phase 0) do not exist yet:

- **Desktop application key: no delete rights.** Capabilities exactly
  `listBuckets, listFiles, readFiles, writeFiles`. Never `deleteFiles`, never
  `writeBuckets` (it can rewrite lifecycle rules and shorten the recovery window),
  never `bypassGovernance`. restic (0.15+) detects a delete-less B2 key and *hides*
  files instead of deleting them, so backups and even retention keep working.
- **B2 lifecycle rule is the janitor:** `daysFromHidingToDeleting >= 30`, set once with
  master credentials. **Set to 90 on both buckets, 2026-08-17** (the requirement was a
  floor, not a target, and the operator normalized both drives on one rule rather than
  splitting them as the backup plan specified). Hidden files purge themselves after that.
  **That window is the entire reaction time**; nothing on this machine can shorten it,
  which is the property that matters and the reason it is set generously.
- **Retention switches to `--keep-within`** (time-based), not the current
  count-based `--keep-hourly/daily/monthly`. A compromised client can inject
  snapshots to rotate real history out of count-based policies; within-a-window
  policies do not rotate.
- **Real pruning becomes a deliberate act:** quarterly, human-initiated, with the
  master key fetched from Bitwarden, after eyeballing `restic snapshots`. Not a
  timer on this machine.
- **Do not reach for B2 Object Lock:** restic cannot init or operate in an
  Object-Lock bucket (it writes and removes `locks/` files; upstream issue open
  since 2019). The hide-plus-lifecycle pattern above is the supported equivalent.
  If hard WORM is ever genuinely needed, rustic (restic-compatible, lock-free) is
  the escape hatch.
- **The library bucket is a stronger case, not a weaker one.** It holds the `library`
  repo, which is never pruned, so nothing is ever hidden and nothing ever needs
  reaping. Give it **no lifecycle deletion rule at all** and a delete-less key, and
  deletion becomes impossible by construction rather than by policy. This is why it is
  a separate bucket from the Tier 1 repos, which *must* permit lifecycle deletion for
  prune to work. rclone is no longer part of this layer; see the backups plan.
- **Local snapshots, deferred:** root is ext4 today, so there is no local snapshot
  tier. When Phase 3 (disko reinstall) arrives, choosing btrfs would add free
  read-only snapshots as a same-second rollback convenience. Decide then; the B2
  copy is the safety either way. _Amended 2026-09-04: decided at the reinstall: btrfs,
  subvolumes `@`, `@nix`, `@home` (`hardware/nixos-scepter.nix`)._

## Layer 2: free kernel and host hardening

NixOS 26.05 **removed** the hardened profile and the `linux_hardened` kernel (the
April 2025 deprecation went through; the profile had been disabling browser
sandboxing and costing real performance for years). Good riddance for a desktop. We
take the piecemeal subset the NixOS Hardening wiki now recommends, all of it free:

- **sysctls:** `kernel.kptr_restrict=2`, `kernel.dmesg_restrict=1`,
  `kernel.unprivileged_bpf_disabled=1`, `net.core.bpf_jit_harden=2`,
  `kernel.kexec_load_disabled=1`, `kernel.sysrq=0`, `kernel.yama.ptrace_scope=1`,
  `kernel.perf_event_paranoid=3`, reverse-path filtering, ICMP redirects off.
  Two have dev-visible edges, worth knowing rather than skipping: `ptrace_scope=1`
  means attaching a debugger to an already-running process needs sudo (launching
  under gdb still works); `perf_event_paranoid=3` means profiling with perf needs
  sudo.
- **Kernel params:** `slab_nomerge`, `page_alloc.shuffle=1`,
  `randomize_kstack_offset=on`, `vsyscall=none`, `debugfs=off`, `init_on_alloc=1`
  (the one non-free item, roughly 1%, and mainstream distro default; we skip the
  expensive `init_on_free`).
- **Module blacklist:** dead network protocols and museum filesystems (dccp, sctp,
  rds, tipc, ax25, cramfs, jfs, hfs). Free attack-surface removal. We do **not**
  set `security.lockKernelModules` (breaks hotplug).
- **`security.protectKernelImage = true`.**
- **Kept deliberately on:** unprivileged user namespaces (the browser sandbox,
  Podman, and Flatpak need them; disabling them is a net security regression),
  SMT, `mitigations=auto`, the default kernel, the default allocator.
- **Firmware updates: moved to Part 2 (amended 2026-08-08, same day).** fwupd is real
  endpoint security (UEFI CVEs), but it is an *update channel*, so it now rides
  the Airlock firmware channel in `2026-08-08_os-update-security-plan.md` (enabled at
  its U3, surfaced by `airlock pull`, applied only via the separate
  `firmware-apply` door). No longer a Phase 1 deliverable of this plan.
- **Weekly `nix store verify --all` timer:** re-hashes every store path against the
  Nix DB and signatures. This is why AIDE/Tripwire are pointless here: the store
  *is* the integrity database for the whole OS. Honest caveat: it detects drift and
  corruption, not a root attacker who also rewrites the Nix DB. The remaining
  integrity gap is `/boot`, and the answer to that is secure boot (Layer 6), not a
  file checksummer.

## Layer 3: outbound visibility (the LuLu itch)

**OpenSnitch**, the direct LuLu equivalent: interactive outbound prompts, per-app
rules, actively maintained (v1.8.0, Dec 2025), and the only app firewall with a
first-class NixOS module (`services.opensnitch` with declarative rules, plus a Home
Manager unit for the UI). eBPF process attribution, netfilter queue interception.

Eyes-open caveats, so future-us is not surprised:

- **Wayland jank is structural.** The Qt UI cannot self-raise under Wayland; prompt
  popups can appear behind windows. The upstream workaround is forcing X11 through
  xwayland-satellite (`niri-xwayland.nix`), which the Phase 3 `opensnitch-gui` wrapper
  does. So: rules are declared in Nix
  for everything known, the UI is for the event log and occasional prompts, and the
  daemon default stays `allow` (fail-open, visibility mode) until the rule set has
  matured. A prompt firewall that can silently hide its prompt must not be
  fail-closed.
- **UDP throughput ceiling.** Interception queues nearly every UDP packet
  (maintainer's own benchmark: ~120 Mb/s on default config), and browsers speak
  QUIC. An early declared allow rule for the browser keeps HTTP/3 off the queue.
  TCP is unaffected (only the first SYN is inspected).
- **What it is for:** catching the surprise phone-home, the npm postinstall that
  opens a socket, the app that has no business talking to the network. What it is
  not: an exfiltration boundary (principle 2).

Also-rans, for the record: Portmaster is alive under IVPN (the "Safing shut down"
story is wrong; it was an acquisition, Dec 2024) but has no NixOS module and a
heavier daemon. Objective Development shipped an official Little Snitch for Linux
(Apr 2026), web UI neatly dodging the Wayland mess, but its root daemon is closed
source, which violates principle 5. picosnitch (monitor-only, no blocking) is the
fallback if OpenSnitch proves too janky in practice.

## Layer 4: lightweight detection and forensics

_Amended 2026-08-16: the recorder had two holes. Both are closed; the second is the
more general lesson._

**`execveat` was not logged.** The rules named `-S execve` only. audit matches on
syscall *number*, and `execve` is 59 while `execveat` is 322, so a rule listing the
first does not cover the second at all. That gap is the exact shape of fileless
execution: `memfd_create` for an anonymous in-memory image, then `execveat` against its
descriptor. The recorder was blind to the technique an attacker reaches for precisely
to avoid it. Both ABI rules now name `execve,execveat`, verified with a probe that
makes a real `execveat` call: before the change it produced no record, after it lands
with `key=exec`, full exe path and argv. Free, since `execveat` sees essentially no
legitimate use here.

**Retention is a process budget, not a duration.** LAUREL was sized at 16 x 64 MB and
measured under three hours of history, which is shorter than the time it takes to
notice a problem and ask a question about it. The budget was not the cause. `execve`
dominates the stream, and one Noctalia widget polling PipeWire was sustaining ~45 execs
a second: 90% of 187,618 records an hour, from a privacy dot. The widget is fixed and
the budget is now 96 generations (~6 GB; 256 since 2026-09-02, see
`../logging/2026-08-29_logging-status.md`), but the durable part is the method, recorded
in the option description: re-measure after any change to a polling component, with
`journalctl --since -1h | grep -c 'audit: EXECVE'`. Any busy loop on this box can
silently shorten the window, and a recorder whose window is shorter than the
notice-to-question delay answers nothing.

The fleet tools (Wazuh, Falco, Tracee) are all skipped, see the table below. What
one machine actually needs is an answer to "did anything persist itself?" and a
flight recorder for the day something does. On macOS this was BlockBlock; no Linux
equivalent exists, so we compose one from parts:

- **osquery** (`services.osquery`, ~10 lines): scheduled differential queries
  against the persistence surfaces: crontabs, systemd units, startup items, kernel
  modules, `authorized_keys`, `LD_PRELOAD` in process environments. The
  differential logger means an empty diff is a clean bill of health and any new
  line is worth reading. Self-capped by its watchdog (200 MB / 10% CPU); idle in
  practice.
- **auditd, trimmed** (`security.auditd` + `security.audit.rules`): a flight
  recorder, not an alarm. Early `never` rules exclude read/write/futex (the stock
  Neo23x0 ruleset taxes exactly what a compiler does; trimmed, the cost is low
  single digits at worst), keep execve logging, privilege boundaries, and `-w`
  watches on the user persistence paths: `~/.config/autostart`,
  `~/.config/systemd/user`, shell rc files, crontabs, git hooks/template dirs,
  `~/.npmrc`, pip config. `backlog_wait_time=0` so audit pressure drops events
  instead of stalling builds. **LAUREL** on top turns the logs into greppable
  enriched JSON; note the NixOS audit module has no audisp plugin support, so
  LAUREL needs a small hand-rolled wiring, verify at execution time.
- **The Nix home-field advantage:** Home Manager rc files are store symlinks. A
  shell-rc implant must replace the symlink with a regular file, which makes "is
  any managed dotfile suddenly a real file?" a one-line daily check that catches
  the most common user-level persistence trick on Linux. Ships as a timer beside
  the verify timer.
**The Objective-See ports (amended 2026-08-08, same day).** The macOS tooling this
user ran (Objective-See's suite) maps onto this layer, and three of its
paradigms are adopted as first-class deliverables:

- **Instant persistence alerts (the BlockBlock port).** The bullets above record
  and poll the persistence surfaces; this makes them loud: systemd path units
  watching those same few directories and files, firing a desktop notification
  the moment anything writes there. Silent in normal life; unmissable on the day
  it matters. PANIX (Phase 4's validator) doubles as the test harness.
- **The privacy dot (the OverSight port, decided: indicator, not popups).** A
  first-party Noctalia bar widget in the house plugin style: a dot that lights
  while the microphone or camera is live, shows which program is using it, and
  click-opens a panel with detail (device, program, since when, recent history).
  Mechanics, eyes open: all audio flows through PipeWire, so mic detection is
  authoritative from PipeWire's stream state (Quickshell, Noctalia's substrate,
  has PipeWire bindings already). Camera is messier: portal-using apps show up
  in PipeWire, but apps opening `/dev/video*` directly bypass it, so the widget
  pairs PipeWire state with a small open-watcher on the video device nodes.
  Verify that pairing at execution time; the mic half alone is already most of
  the value.
- **The on-demand report (the KnockKnock port).** One command that dumps every
  persistence surface (system and user units, autostart, crontabs, shell rc
  provenance, git hooks, npm/pip config) as a single readable report, split
  into **declared** (generated by this flake) and **undeclared** (present but
  never declared). The second column should always be empty; anything in it is
  drift or an intruder. This split is the Nix home-field advantage made into a
  tool; macOS KnockKnock has no master list to diff against, and we do.

Not ported, for the record: signature-lens tools (What's Your Sign,
TaskExplorer's signing column) have no substrate on Linux; store-path
provenance is our answer. Dylib hijacking mostly evaporates under absolute
store paths; the residual `LD_PRELOAD` vector is already an osquery query
above. RansomWhere?'s behavioral detection stays rejected per the skip table.

- **Optional, off by default:** Tetragon standalone with its host policy library
  (~2% overhead, JSON exec log, the only eBPF fleet tool with sane single-host
  ergonomics) and LKRG (kernel runtime integrity, in nixpkgs). Both are
  post-Phase-2 luxuries; neither blocks anything above.

## Layer 5: supply-chain hygiene (aimed at the actual threat)

The 2025 worm waves moved practitioner consensus toward dependency hygiene, not
desktop sandboxing frameworks. All of this is config, not daemons:

- **Node:** pnpm 10+ already refuses lifecycle scripts by default; set
  `minimumReleaseAge` (24h+ cooldown; every major 2025 npm attack was caught and
  yanked within hours). For npm itself: `ignore-scripts=true` and
  `--min-release-age`. Declared via Home Manager.
- **Python:** prefer `pip install --only-binary :all:` (no sdist code execution);
  uv respects the same discipline.
- **Nix itself:** substituters stay exactly `cache.nixos.org` (+
  `nix-community.cachix.org` at most); trusting a cache key is trusting arbitrary
  code into closures. Per-project caches go in `trusted-substituters` (opt-in per
  invocation), never system-wide. Never widen `trusted-users`. Audit
  `~/.local/share/nix/trusted-settings.json` once for keys accepted via
  `accept-flake-config`. Review `flake.lock` diffs like lockfiles (they are), on
  the monthly update cadence already in the backlog.
- **Secrets in git:** promote the backlogged gitleaks/ripsecrets pre-commit hook
  from policy to gate. Given the auto-commit-push agent workflow, this stops being
  optional.
- **Untrusted code runs contained:** Podman is already here; for quick
  one-offs, bwrap/nixpak wrappers (no secrets mounted, no `~/.ssh`, deny-by-default
  egress). Firejail is skipped on the setuid-root grounds below.
- **The browser stays native and current.** Never Flatpak the browser (it trades
  Chromium's excellent native sandbox for a weaker shim). "Current" rides the
  rebuild cadence: on nixos-unstable, the flake update IS the browser security
  patch channel, which is one more reason the monthly-or-better cadence matters.

_Amended 2026-08-08, same day: this layer grew a Part 2._ The update lifecycle
itself (how `flake.lock` bumps are built, scanned, quarantined, reviewed, and
accepted) is now its own companion plan: `2026-08-08_os-update-security-plan.md`. It
supersedes the bare "monthly cadence" line above with a full pipeline.

## Layer 6: physical access: boot chain and USB

_Amended 2026-08-16: attached storage was the unguarded half of this layer._ Layer 6
was written about the boot chain and about USB devices, and said nothing about the
filesystems already bolted into the machine. Two gaps, both closed.

**The dual-boot Windows volume was mounted read-write at `/run/media`.** `ntfs3` does
not read NTFS security descriptors, so every file on it, registry hives included,
reported as owned by `simmeringc` with permissive bits. It reached the desktop through
udisks/gvfs rather than fstab: one click in a file manager, no prompt.
`my.security.hiddenDisks` now sets `UDISKS_IGNORE=1` matched on `ID_SERIAL_SHORT`,
which covers that disk's ESP and recovery partitions too and cannot catch the WD Blue
or the T7 (separate physical disks). Root can still mount it deliberately, which is the
intended escape hatch. Booting Windows is untouched: firmware and systemd-boot never
consult udev.

**udisks mounts were executable.** udisks applies `nosuid,nodev` but not `noexec`, so a
binary on any drive attached to this machine could be run in place.
`my.security.udisksMounts.noexec` adds it globally through
`/etc/udisks2/mount_options.conf`, merging with the per-filesystem defaults so uid/gid
handling survives. Verified by remount rather than assumed, because losing the merge
would silently produce root-owned mounts. Cost: nothing on those drives runs in place;
copy to the SSD first, or mount that one volume with `-o exec`.

A forensic review of the exposure window found nothing: no execution from the mount
anywhere in the boot, no Wine or Proton process overlapping it, no thumbnailer or
indexer touching it, no persistence changes, and clean `ntfs3` kernel logs. The window
was bounded at 13m42s by the `ntfs3` module load timestamp, which is the useful trick
here: a filesystem driver that is a module cannot have mounted anything before it
loaded.

_Pending at the time of writing:_ `nvme1n1p3` still reads `HintIgnore: false` because
it was never re-probed after the rule landed, so it is unmounted but still
click-mountable until a reboot or `sudo udevadm trigger --subsystem-match=block
--action=change`. WD Blue picks up `noexec` on its next mount.

_Amended 2026-08-08, same day: this setup is intended to travel._ That changes two
things. The boot chain (LUKS, TPM, lanzaboote) stops being an endgame nicety and
becomes the most important pending item on the whole plan: a stolen unencrypted
NVMe is game over regardless of every layer above, so backup plan Phase 3 should
not drift. And USBGuard graduates from "skipped" to a scheduled phase (below).

Backup plan Phase 3 (disko, LUKS, TPM, lanzaboote, in that order, verifying boot
between each) stands unchanged. Research adds confidence and one detail:

- lanzaboote hit v1.0 (Dec 2025) and v1.1 (Jun 2026); field reports are
  set-and-forget. Daily-driver ready.
- LUKS alone leaves `/boot` writable by an evil maid; secure boot with our own keys
  is what closes it. That was already the plan; now it has a citation.
- **The added detail:** TPM2 auto-unlock bound only to PCR 7 is bypassable with
  physical access. Enroll with a PIN (`systemd-cryptenroll --tpm2-with-pin=yes`) or
  bind additional PCRs (7+11). Short PIN at boot beats typing a full passphrase and
  actually resists the attack.

_Amended 2026-09-04: Phase 3 landed 2026-09-03 (LUKS2 root, TPM2 unlock, lanzaboote), with
the TPM bound to PCR 7 alone and no PIN; the reasoning for that choice is in
`../boot/2026-09-04_secure-boot-chain.md`._

**USBGuard**, scheduled (Phase 5). An allowlist for USB devices: anything not on
the list never enumerates, which defeats BadUSB (the charger, cable, or stick that
silently claims to be a keyboard and types commands). The NixOS module is mature,
and declarative rules have a property that fits this repo exactly: they are
immutable at runtime (the IPC cannot edit them), so a temporary allow is a CLI
command that evaporates at reboot and a permanent allow is a one-line rule
committed to git. The trade is real but small: one command the first time a new
device is plugged in.

The known failure mode is locking your own keyboard out, so enabling follows a
safe sequence rather than a toggle. This is the "existing peripherals keep
working" guarantee:

1. **The allowlist is generated, not guessed.** `usbguard generate-policy` runs
   with every peripheral attached and its output is committed as the declarative
   rules. Rules match by device identity, not port, so replugging elsewhere or
   moving the hub keeps working. Current inventory, captured 2026-08-08
   (regenerate at execution time; the hub is allowlisted and devices behind it
   get their own rules):

   | Device | ID | Role |
   |---|---|---|
   | Foxconn / Hon Hai | `0489:e10a` | onboard Bluetooth controller. The MX Master rides this; blocking it kills the mouse |
   | MSI Mystic Light | `0db0:0076` | motherboard RGB controller |
   | Genesys Logic hub | `05e3:0608` | external hub; keyboard and pointer sit behind it |
   | NuPhy Air75 V3 | `19f5:1028` | keyboard |
   | Compx Teevo Terra Pro | `3554:f522` | pointing device / receiver |

2. **First rebuild is observe mode:** implicit policy stays `allow`, nothing is
   blocked, and `usbguard list-devices` must show every present device matched by
   an explicit rule rather than the default. Zero risk, pure verification.
3. **Then block mode with a safety net:** implicit policy flips to `block` for
   new devices, but `presentDevicePolicy = "allow"` for a one-week soak, meaning
   anything already attached at boot always works. A dead keyboard at the login
   screen is impossible in this state.
4. **Endgame after the soak:** `presentDevicePolicy = "apply-policy"`, because
   "was present at boot" is precisely the hotel-room attack (implant plugged in
   while the machine is off). By then the rules have proven they cover the real
   peripherals through daily use.
5. **Early boot is untouched.** USBGuard is not in the initrd, so the keyboard
   still types the LUKS PIN before the daemon ever starts.

## What we deliberately skip

| Tool | Why |
|---|---|
| ClamAV | 60% detection of commodity malware in the one big empirical test, mostly Windows signatures, ~1.5 GB resident, and 14 parser CVEs patched Mar-Aug 2026 alone. Root process parsing attacker files: net attack surface. Would have caught none of the incident record. One-shot `clamscan` in a container if a file is ever bound for a Windows machine. |
| Wazuh | An 8 GB SIEM stack to watch one machine's crontab. Fleet tool. |
| Falco | Engine not in nixpkgs; default rules are container-oriented and fire on debuggers and dotfile greps. Packaging burden exceeds the value for one host. |
| Tracee | Maintenance mode upstream; a stale security daemon on a fresh kernel is backwards. |
| AIDE / Tripwire | `nix store verify` already checksums the OS against a signed database. |
| rkhunter / chkrootkit | Signature lists from another decade, famous false-positive generators; not in nixpkgs. |
| Hardened profile / kernel | Removed from NixOS 26.05 entirely; its costly pieces (SMT off, scudo, userns off) were wrong for a desktop anyway. |
| firejail | setuid-root sandbox, a contradiction in terms (CVE-2022-31214 was a full local root). bwrap/nixpak do the same job unprivileged. |
| SELinux | Still effectively unsupported on NixOS; the store cannot carry labels. |
| Canary files | By the time one fires, encryption is running; recovery is the backup either way. Every FOSS canary tool found is dead or stale. |
| fail2ban | No sshd on this box; nothing to ban. |

## Performance ledger

| Layer | Cost |
|---|---|
| sysctls, kernel params, blacklist | ~0 (`init_on_alloc` ~1%, distro-default elsewhere) |
| verify + symlink timers | 0 steady-state; periodic I/O bursts (fwupd moved to Part 2's ledger) |
| persistence alerts + privacy dot | 0; event-driven watchers, idle until something actually happens |
| OpenSnitch | ~0 on TCP (first SYN only); UDP ceiling dodged with a browser QUIC rule |
| osquery | watchdog-capped 200 MB / 10%; idle in practice |
| auditd trimmed + LAUREL | low single digits worst case on exec-heavy builds; measure with a before/after `make -j` |
| USBGuard | 0 (one rule-list check when a device is plugged in; nothing in any hot path) |
| Everything skipped | the budget stays spent on nothing: SMT on, mitigations auto, default kernel, no resident scanner |

## Execution phases

Each phase is one commit-and-rebuild, verified before the next. Feature modules land
under `modules/features/security/` with `my.security.*` options, per the paradigm.

**Status 2026-08-08: Phases 1-5 IMPLEMENTED and building green (all wired in
`modules/hosts/nixos-scepter.nix`), landed in SAFE starting states, including LAUREL (via a
build-fix overlay) and the OverSight privacy dot (a Noctalia plugin). Not yet activated
(`nixos-rebuild switch`), because activation changes the live dev environment
(ptrace/perf need sudo after this) and the plan's verification is human-in-the-loop.
The runbook below is what remains.** Phase 0 is still blocked on the B2 account; the
outstanding work is activation plus the live-verify/soak steps (no code left to write in
Phases 1-5).

_Amended 2026-09-15: **Phase 0 is moot, because B2 no longer exists.** Both buckets were
emptied and deleted and both scoped keys with them
(`../../storage/2026-08-08_backup-encryption-plan.md`, the 2026-09-15 amendment). Every
Layer 1 control below — delete-less keys, the lifecycle rule as janitor, prune leaving the
machine, the reasoning about Object Lock — was protecting a cloud repository that is gone,
so none of it is live and none of it can be re-established without a new repository first.
What that removes is the whole ransomware story this plan told: there is no append-only
copy out of reach of this machine any more, only two local copies that anything running as
the user can reach and encrypt. usbguard's observe -> block ladder is the one open item
that is still real._

_Amended 2026-09-04: every Phase 1-5 unit has been active since 2026-08-23; Phase 0
happened (delete-less keys), and restic is off by decision since 2026-09-02. The runbook
below is history; usbguard's observe -> block ladder is the one open item._

- **Phase 0, rides the backup plan (PENDING B2):** the Layer 1 amendments. The B2 keys
  get created delete-less, the lifecycle rule goes to 30 days, retention flips to
  `--keep-within`, prune leaves the machine. This is a handoff to the backup work
  in flight, not a new module.
- **Phase 1, free hardening (LANDED):** `security/hardening.nix` (sysctls, params,
  blacklist, protectKernelImage) and `security/store-verify.nix` (verify timer +
  the HM symlink-drift check). fwupd left this phase 2026-08-08: it rides Part 2's
  Airlock firmware channel (U3) instead. REMAINING: reboot to apply kernel params;
  confirm the debugger and perf edges are livable.
- **Phase 2, supply chain (LANDED):** `security/supply-chain.nix` (mkForce-pinned
  cache trust anchor + `accept-flake-config = false`; npm/pnpm `ignore-scripts`).
  gitleaks pre-commit already landed (`.githooks/`). REMAINING: one-time manual audit
  of `~/.local/share/nix/trusted-settings.json`; per-project release-age cooldowns.
- **Phase 3, OpenSnitch (LANDED, tuned live):** `security/opensnitch.nix`, fail-open
  daemon + a precedence allow-loopback rule (localhost never prompts). First activation
  with no rules flooded prompts (incl. immich's own ::1 traffic), so after live use the
  host was set to `my.security.opensnitch.mode = "log-only"`, which declares a catch-all
  allow rule (`999-observe-allow-all`, regexp `.*` on dest.ip) so the daemon always has an
  answer and never asks. That rule, not the absence of a window, is what keeps the mode
  quiet: the daemon asks whatever GUI is connected regardless of how it started, so
  suppressing autostart alone still prompts the moment anyone opens the window. Every
  connection is still recorded; the events view logs what a rule allowed and is not
  limited to prompts. Launch the GUI with `opensnitch-gui`, never `opensnitch-ui`
  directly: the wrapper pins the GUI to allow (the GUI overwrites the daemon's
  DefaultAction while connected, so a GUI defaulting to deny turns the fail-open daemon
  fail-closed and prompts nobody answers become real blocks, DNS included), forces Qt onto
  xcb (the prompt dialog reads `QCursor.pos()`, which Wayland does not report, and the
  AttributeError kills the GUI on the first prompt), scales the UI to the output (Qt
  renders at native pixels under xwayland-satellite), and opens the window through its
  tray item (the GUI hides itself whenever a tray exists and has no flag to override it,
  so launching it otherwise looks like nothing happened). ProcMonitorMethod = proc (ebpf
  is the live tune-up). On the record: log-only + fail-open is visibility, not
  enforcement; enforcement starts by flipping mode to "prompt", which drops the catch-all
  and hands decisions back to the prompts.
- **Phase 4, detection (LANDED):** `security/osquery.nix` (persistence query pack),
  `security/auditd.nix` (trimmed rules + LAUREL, wired via `my.security.auditd.laurel`
  behind a small overlay that fixes laurel's 0.7.3 bindgen break against linux-7.1 UAPI
  headers), `security/persistence.nix` (the BlockBlock path-unit alerts, narrowed to the
  non-HM-churned surfaces `~/.config/autostart` + `~/.local/bin` so rebuilds do not
  false-fire, plus the KnockKnock `persistence-report` CLI), and
  `security/privacy-indicator/` (the OverSight port: a Noctalia plugin whose backend
  `privacy-status` is verified against a live capture; mic = a running PipeWire
  Stream/Input/Audio node minus the RNNoise plumbing, camera = a held `/dev/video*` fd).
  REMAINING (live-verify only, no code): the privacy dot rendering in the bar (restart the
  shell; there is no webcam on this box, so camera detection is unverified until the
  travel laptop); LAUREL populating `/var/log/laurel/audit.log`; a PANIX canary test; a
  before/after `make -j` to size auditd overhead. _Amended 2026-09-04: the dot and LAUREL
  are both verified live; the recorder's state is `../logging/2026-08-29_logging-status.md`._
- **Phase 5, USBGuard (LANDED in observe):** `security/usbguard.nix`
  (`my.security.usbguard.mode`), generated hash allowlist embedded, mode = observe
  (blocks nothing). REMAINING the safe sequence: regenerate rules on the travel
  hardware, then advance mode observe -> block-soak (~a week) -> block, verifying
  keyboard, the Bluetooth-path mouse (`0489:e10a`), and a hub replug at each flip.
- **Phase 6, optional luxuries, unscheduled:** Tetragon, LKRG, nixpak wrappers for
  anything that starts feeling risky, btrfs decision at disko time.

## Better than the Mac was?

Yes, where it counts, with one honest regression. The Mac stack (LuLu, BlockBlock,
KnockKnock) was visibility bolted onto an opaque OS. Here the OS itself is the
control: the entire system is a signed, checksummed, git-reviewed artifact
(`nix store verify` is KnockKnock for the whole OS), persistence surfaces are
enumerable and mostly symlinks into a read-only store, recovery is an undeletable
offsite history instead of Time Machine on the same desk, and the LuLu equivalent
exists with declarative rules. The regression: Linux has no code signing or app
notarization, so no outbound firewall here can promise what LuLu promises on macOS.
That gap is structural, and the mitigation is everything else in this plan.

## Sources

The load-bearing ones; research threads were compiled 2026-08-08.

- Threat record: [Shai-Hulud](https://www.wiz.io/blog/shai-hulud-npm-supply-chain-attack) and [second wave](https://securitylabs.datadoghq.com/articles/shai-hulud-2.0-npm-worm/); [PyPI litellm incident report](https://blog.pypi.org/posts/2026-04-02-incident-report-litellm-telnyx-supply-chain-attack/); [Arch AUR incident](https://archlinux.org/news/active-aur-malicious-packages-incident/); [GlassWorm](https://www.koi.ai/blog/glassworm-first-self-propagating-worm-using-invisible-code-hits-openvsx-marketplace); [tj-actions](https://www.wiz.io/blog/github-action-tj-actions-changed-files-supply-chain-attack-cve-2025-30066); [Google zero-day trends](https://cloud.google.com/blog/topics/threat-intelligence/2024-zero-day-trends).
- AV: [Splunk ClamAV detection study](https://www.splunk.com/en_us/blog/security/how-good-is-clamav-at-detecting-commodity-malware.html); [ClamAV advisories](https://blog.clamav.net/).
- Backups: [restic B2 hide fallback PR #2398](https://github.com/restic/restic/pull/2398); [Object Lock issue #2202](https://github.com/restic/restic/issues/2202); [append-only B2 walkthrough](https://medium.com/@benjamin.ritter/how-to-do-ransomware-resistant-backups-properly-with-restic-and-backblaze-b2-e649e676b7fa); [fake-snapshot rotation thread](https://forum.restic.net/t/is-a-safe-forget-command-possible-when-the-append-only-client-was-compromised/4543); [CISA ransomware guide](https://www.cisa.gov/stopransomware/ransomware-guide).
- NixOS: [hardened profile deprecation](https://discourse.nixos.org/t/proposal-to-deprecate-the-hardened-profile/63081); [NixOS hardening wiki](https://wiki.nixos.org/wiki/NixOS_Hardening); [nix store verify](https://nix.dev/manual/nix/2.28/command-ref/new-cli/nix3-store-verify); [cache trust](https://garnix.io/blog/stop-trusting-nix-caches/); [lanzaboote releases](https://github.com/nix-community/lanzaboote/releases); [TPM2 unlock bypass](https://oddlama.org/blog/bypassing-disk-encryption-with-tpm2-unlock/).
- Tools: [OpenSnitch](https://github.com/evilsocket/opensnitch) and its [UDP benchmark](https://github.com/evilsocket/opensnitch/discussions/1104) and [Wayland issues](https://github.com/evilsocket/opensnitch/wiki/GUI-known-problems); [osquery](https://osquery.readthedocs.io/en/stable/); [Neo23x0 auditd perf issue](https://github.com/Neo23x0/auditd/issues/122); [LAUREL](https://github.com/threathunters-io/laurel); [Tetragon benchmarks](https://www.infoq.com/news/2023/11/kubernetes-ebpf-tetragon/); [Elastic persistence primer](https://www.elastic.co/security-labs/primer-on-persistence-mechanisms); [PANIX](https://github.com/Aegrah/PANIX); [pnpm supply-chain settings](https://pnpm.io/supply-chain-security).
