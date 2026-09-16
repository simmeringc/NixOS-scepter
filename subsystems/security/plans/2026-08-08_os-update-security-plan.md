# 2026-08-08_os-update-security-plan.md: OS update lifecycle security plan (part 2)

_Snapshot: 2026-08-08, amended 2026-08-23 (Airlock renamed security-manager; the CLI keeps `airlock` as an alias and this record keeps the old name as history). Status: U1-U4 IMPLEMENTED 2026-08-09 and building green
(`modules/features/security/airlock/`: the `airlock` CLI, the `my.security.airlock`
module with the declared quarantine policy and weekly pull timer, fwupd as the
firmware door, and the Noctalia review plugin). U0's habit is superseded by the CLI
on day one. Remaining is live verification, not code: the first real `airlock pull`
(exercises vulnxscan feeds, the claude agent pass, and the branch push), the widget
appearing in the bar after a shell restart, and the timer firing on schedule. Part 2
of the security plan: `2026-08-08_endpoint-security-plan.md` is Part 1 (posture); this
is the update lifecycle (how third-party code is allowed onto the system over time).
`2026-08-11_ingest-security-plan.md` is Part 3 (the data lifecycle) and
`2026-08-16_app-sandboxing-plan.md` is Part 4 (what an application may touch once it is
running). Part 1's threat model motivates everything here: the documented attacks arrive
as package updates. Part 4 covers the case this door cannot: third-party code that
arrives inside an application rather than as a package, which is how all 67 Obsidian
community plugins got here._

_Name map, 2026-09-04 (the rename of 2026-08-23, applied to every old name below):
`security/airlock/` -> `security/security-manager/` (the module is `update-pipeline.nix`);
`my.security.airlock.{enable,autoPull,quarantine.*,firmware.enable}` ->
`my.security.manager.updates.{enable,autoPull,quarantine.*,firmware.enable}`;
`/etc/airlock/config.json` -> `/etc/security-manager/config.json`; `~/.cache/airlock` ->
`~/.cache/security-manager`; user unit `airlock-pull` -> `security-manager-pull`; the
whitelist -> `security-manager/_outputs/whitelist.csv` (still absent)._

_Amended 2026-08-29 (recorded 2026-09-04): the standalone Quickshell window (`app/` beside
the module), the Noctalia review plugin and `app/Docs.qml` no longer exist as such. The
five Quickshell apps merged into one System Settings window on 2026-08-29; the security
window is its Security section (`modules/features/desktop/system-settings/app/security/`,
copy in `SecurityDocs.qml`), `security-manager gui` and `airlock gui` exec
`system-settings gui security`, and the bar plugin is `sc-system-settings`. U4 and the
application notes below describe the 2026-08-09 build as it was._

## The fear, and the two facts that shrink it

The stress is legitimate: everything on this machine is open source, anyone can
push to upstreams, publishing velocity is way up in the AI era, and most of it is
unaudited. But two NixOS facts change the shape of the problem before any new
tooling exists:

1. **Nothing on this system updates itself.** `flake.lock` pins every input to an
   exact revision with a content hash. No daemon pulls updates, no package drifts,
   no "auto-update" exists. The entire OS changes at exactly one moment: when we
   bump the lock and rebuild. Unlike npm or homebrew or apt-with-unattended-
   upgrades, the default state is frozen. The whole update-security problem
   reduces to one question: **what vets a lock bump?**
2. **Rollback is native and total.** Every rebuild is a new generation; old
   generations stay bootable until deliberately pruned (the weekly GC is
   generation-preserving by design). "Last known good" is not a
   feature to build; it is the boot menu. And the store is content-addressed, so
   the previous closure is still on disk, intact, verifiable.

So this plan does not need to invent snapshotting, caching, or rollback. It needs
to build the vetting gate in front of the one moment code changes, and close the
few side channels that bypass the lock.

## Where third-party code actually enters this system

Enumerated honestly, with control status:

| Channel | What | Control today |
|---|---|---|
| `flake.lock` bump | the OS, every app, every library (nixpkgs + home-manager + flake-parts + import-tree + ...) | manual, unreviewed beyond eyeballs. **This plan's subject.** |
| Dev package managers | npm/pnpm/pip/cargo pulling into projects | Part 1 Layer 5 (ignore-scripts, release-age cooldown, lockfiles) |
| Pinned third-party fetches | fetchFromGitHub/fetchurl with hash (Noctalia plugins, Buzz .deb) | frozen by hash; changes only when we bump the hash. Rides this plan's review lane |
| Browser + extensions | Chrome (Brave since 2026-08-25) auto-updating itself is off (it is nixpkgs-pinned here), but **extensions auto-update from the Chrome Web Store** | residual accepted channel; mitigation is a minimal extension list (today: Bitwarden only; _amended 2026-09-04: Chrome is gone, `brave.nix` declares no extensions, and the profile owns them through Brave Sync_). Extension additions are config changes and get reviewed as such |
| Firmware | fwupd from LVFS | vendor-signed, deliberate `fwupdmgr update`; surfaced through Airlock (coupled 2026-08-08, see the tool section and U3) |
| Binary caches | substituted builds | trust pinned to cache.nixos.org keys (Part 1 Layer 5); lock hashes verify content regardless |

The first row is where nearly all bytes and nearly all risk arrive. Everything
below is the pipeline for that row.

## The reference workflow, and its mapping

The target UX, as described: a server that on updates builds and caches every
tool, scans it (CVE feeds and more), records release notes in a DB; a TUI showing
version-to-version release notes; accepting an update starts a quarantine
(default 14 days, none for trusted own tooling, longer for risky things); at
quarantine end everything is rechecked against multiple CVE APIs before unlock;
old versions are retained until update-cycle +2 as last known good.

Every element of that maps onto Nix-native machinery, most of it already present:

| Reference element | This design |
|---|---|
| Server builds and caches each candidate | `nixos-rebuild build` of the candidate lock on this machine: builds everything, proves it compiles, and the closure lands in the store, which *is* the cache. Applying later is instant. (A dedicated build host + own signed cache is the multi-machine endgame, not needed for one box.) |
| Scan on update, known CVEs "and other stuff" | sbomnix generates an SBOM from the candidate closure; vulnxscan aggregates **vulnix + grype + osv-scanner** over it (three independent feeds; all four tools verified in nixpkgs today) |
| Release notes into a DB | a per-candidate report file committed to the update branch: `nvd diff` version manifest, input revision ranges, changelog links, scan output, triage. Git history of reports is the DB |
| TUI to review and accept | **Airlock** (the tool section below): tray icon, review panel, Run-updates and Apply buttons, backed by a CLI that owns the pipeline. The pull request and committed report remain the underlying record; the GUI is the daily face |
| Quarantine per SBOM, default 14 days | quarantine per **flake input** (the Nix-shaped unit), policy table below; default chosen here is **7 days** (decision 2026-08-08); the candidate branch must age out before apply |
| Day-14 recheck against multiple APIs | the apply gate reruns vulnxscan at quarantine end: CVE feeds move, and what was clean at day 0 may be flagged by day 7. That delta is the entire point of quarantine |
| Old versions kept to cycle +2 | generations + git: every previous system remains a boot-menu entry until pruned, and every previous lock is one `git checkout` away. Strictly stronger than +2 |

## The pipeline

One cycle, end to end:

1. **Candidate.** On a schedule (weekly), `nix flake update` runs on a branch
   `updates/YYYY-MM-DD`. Nothing touches main.
2. **Build, never switch.** `nixos-rebuild build --flake .#nixos` on the branch.
   A failed build kills the candidate. A successful one leaves the full closure
   in the store, ready-to-apply.
3. **Manifest.** `nvd diff /run/current-system ./result`: every package that
   changed and its version delta, plus `nix store diff-closures` for size/paths,
   plus `nix-diff` between the current and candidate system derivations. nvd
   answers "which versions changed"; nix-diff answers the sharper question,
   "which *build instructions* changed": a repointed source URL, an added patch,
   a new build phase, a surprise dependency. That is the recipe layer, and it is
   the one layer small enough to actually audit.
4. **Scan.** sbomnix SBOM of the candidate closure, vulnxscan (vulnix + grype +
   osv) against it, compared against the same scan of the *current* system so the
   report shows what the update fixes as well as what it drags in. Expectation
   set now: Nix patches CVEs without bumping versions, so scanners over-report;
   findings are triage input, not a red/green gate, and a maintained whitelist
   file suppresses the known false positives.
5. **Triage report (the AI layer).** A scheduled agent writes the human-readable
   review onto the branch: what changed and why it changed (release notes and
   commit ranges for the top-level packages, not all ~2000 closure paths), scan
   deltas, and anomaly flags: an input moving off a release tag, a brand-new
   dependency entering the closure, an unusually large version jump, a package
   changing hands upstream where detectable. The sharpest heuristic is the
   two-line rule: a routine nixpkgs bump touches a version string and a hash and
   nothing else, so any recipe diff that *also* edits build phases, adds a patch,
   repoints `src`, or grows a dependency is exactly where an in-nixpkgs attack
   has to show itself, and gets read closely (a curl-pipe in a postInstall is the
   canonical red flag). This is tedious-but-shallow reading, which is what AI is
   for, and it is where indiscriminate pulling becomes informed accepting. The
   agent writes the report; it does not merge.
6. **Quarantine.** The branch ages per the policy table. The world's immune
   system works during this window: every major 2025 npm attack was detected and
   yanked within hours to days; the xz backdoor was caught inside three weeks.
   Waiting out the window outsources detection to the entire ecosystem's
   scrutiny, which no local scanner matches.
7. **Merge gate.** At quarantine end: rerun the scan (fresh feeds), skim the
   report, merge. Merging is the only accept. Then `nixos-rebuild switch`, which
   is instant because step 2 already built everything.
8. **Retention.** Nothing to do: the previous generation is in the boot menu,
   the previous lock is in git, the previous closure is in the store until GC.

## Quarantine policy

| Input class | Quarantine | Reasoning |
|---|---|---|
| This repo's own files | none | our code, reviewed at commit time |
| nixpkgs, home-manager, flake-parts, import-tree | 7 days (was 14 at first writing; tightened to 7 by decision, 2026-08-08: the documented worm yank-latency is hours to days, so 7 keeps nearly all of the protection at half the staleness) | large, heavily-watched projects; the window lets the ecosystem catch what scanners cannot |
| Third-party app flakes and pinned-hash fetches (Noctalia plugins, Buzz .deb, future inputs) | 30 days, plus actually reading the upstream diff | small projects, few eyes, the AUR-attack shape from Part 1's threat model |
| Security expedite lane | same day, after scan + report review | see below |

**The expedite lane, because quarantine has a cost.** Freshness is itself a
security property: browser and critical-CVE fixes ride the same nixpkgs bumps we
are deliberately delaying, and holding a browser 0-day fix for 7 days is a worse
trade than taking it early. So a candidate carrying a fix for an actively
exploited or critical CVE in exposed software (browser first of all) can jump the
queue: pipeline runs in full, human reads the report, merges same-day with eyes
open. nixpkgs is all-or-nothing per lock revision, so jumping the queue takes the
whole bump; the surgical alternative (a second, always-fresh nixpkgs input pinned
just to the browser package, quarantining everything else) is a known pattern and
stays in the back pocket unless expedites become frequent.

## The tool: Airlock (working name)

_Decided 2026-08-08, same day: the interface does not stay a pull request. We build
the updater._ The chore is permanent, because on a declarative system the update
IS a declaration, and declarations get reviewed; a permanent weekly chore
deserves first-class tooling, not raw git plumbing. Nix has no such tool to
reuse: `nix flake update` pulls, `nixos-rebuild` applies, nvd and nix-diff
diff, `nh` prettifies. Nothing orchestrates pull, build, scan, review, wait,
apply. Airlock is that orchestration. The name is a working title, and the
metaphor is the design: everything inbound sits in the airlock, gets inspected,
and the inner door opens only on a deliberate press.

- **`airlock`, the core CLI, owns the pipeline.** `airlock pull`: candidate
  branch, build, manifest, CVE scan, agent pass, report on the branch, one
  command, fully automatic. `airlock status`: what is waiting, each input's
  quarantine clock, verdicts. `airlock report`: the full readable review.
  `airlock apply`: merge + switch, the only inner door. `airlock rollback`:
  the previous generation, named. Everything the GUI can do, the CLI can do;
  the GUI is a face, not a brain.
- **State.** Git stays the source of truth (candidate branches, committed
  reports). A small local index (SQLite) caches what the GUI needs to render
  fast: package deltas, release notes, scan and agent verdicts, clock
  deadlines. It is rebuildable from git; losing it loses nothing.
  _As built (2026-08-09): the index is a JSON sidecar committed beside each report
  (`report_<date>.json`), read via `git show`; the rebuildable-from-git property
  holds by construction and there is no local database to lose. SQLite returns
  only if candidate volume ever makes `git show` slow, which one box will not._
- **The agent pass runs against every update, no exceptions.** Each candidate
  gets an agent with the nvd manifest, the nix-diff recipe delta, input commit
  ranges, and release notes, and one standing question: is anything suspicious
  here? Two-line-rule violations, surprise dependencies, off-tag inputs,
  curl-pipes in build phases. Verdict and reasoning go into the report. The
  division of labor: CVE feeds catch the known, the agent hunts the anomalous,
  and the 7 days let the world catch what both miss.
- **Firmware channel (coupled 2026-08-08).** fwupd rides inside Airlock as a second
  door, never a second pipeline: `airlock pull` also runs `fwupdmgr refresh` +
  `get-updates` and folds pending firmware into the report; `airlock status`
  shows it beside the input clocks; `airlock apply` never touches it. Firmware
  applies only via a separate explicit `airlock firmware-apply` (a thin wrapper
  over `fwupdmgr update`, release notes on screen), because a Nix generation
  rollback cannot roll back a BIOS: the flake channel gets quarantine + undo,
  the firmware channel gets vendor signing + a deliberate press, and the two
  must never share an apply button.
- **Scheduler.** A systemd user timer runs `airlock pull` weekly. By review
  day the candidate is already built (the closure cached in the store),
  scanned, triaged, and aging. The human part of the chore is reading and one
  button.
- **GUI.** A tray presence plus a review surface. The natural home on this
  desktop is a Noctalia plugin, since the shell already hosts our first-party
  plugins and a StatusNotifier tray: a tray/bar icon showing state (idle,
  aging, ready to apply, expedite flagged), a panel listing each candidate
  with its summary, release notes, scan and agent verdicts, and the two
  buttons that matter: **Run updates** (trigger `airlock pull` now) and
  **Apply** (enabled only when the clock has run out, or through the expedite
  path with the report on screen). Deep reading opens the full report in the
  editor. If the plugin surface proves too cramped for real review, the
  fallback is a small dedicated window driven by the same CLI; the
  architecture does not care which face wins.

Cadence, on the record: weekly. Pull is automatic, review is human, apply is
deliberate. That is the declared-update tax, paid knowingly.

## What this catches, and what it cannot

On the record, so nobody oversells it later:

- **Caught: worm-speed attacks.** The 2025-2026 incident class (packages
  compromised, detected, and yanked within hours or days) is defeated by the
  quarantine window nearly outright. This is the highest-value control against
  the documented threat.
- **Caught: known CVEs.** Three independent feeds at candidate time and again at
  the merge gate.
- **Caught or flagged: anomalies.** Inputs drifting off tags, surprise
  dependencies, giant version jumps: the triage report makes them visible before
  they are running code.
- **Not caught: the patient implant.** An xz-class backdoor, inserted by a
  trusted maintainer and dormant for months, sails through scanners, quarantine,
  and release-note review. No local pipeline catches it; the world caught xz via
  one person's profiling curiosity. The honest defenses are the ones already in
  Part 1: minimal inputs, minimal trust anchors, outbound visibility, recovery
  nobody can delete. Update hygiene narrows the funnel; it does not close it.

## The commit-signing gap, on the record

nixpkgs does not require signed commits. RFC 100 (mandatory commit signing) died
in 2024, partly because enforcement would break PRs merged through GitHub's web
UI; Guix authenticates its channel commits; Determinate sells signed "Secure
Packages" on top of nixpkgs. The gap is real. What it does and does not mean
here:

- **What required signing would buy:** protection against account takeover of a
  committer (a phished session token cannot produce a validly signed commit if
  keys are hardware-bound) and against tampering at the repo host. Both are real
  scenarios; the 2025 npm waves were mostly exactly that phish.
- **What it would not buy:** anything against a malicious or coerced maintainer
  signing their own backdoor, or against a compromised *upstream* release, which
  is the far larger surface (the xz lesson). Guix's model does not solve those
  either.
- **Where our trust actually anchors, today:** the lock pins an exact rev whose
  content hash makes post-lock tampering evident; substituted binaries must be
  signed by cache.nixos.org (`require-sigs` is the default) and correspond to a
  public Hydra build of that public rev; and this pipeline reads the recipe
  layer, which is precisely where an in-nixpkgs attack must eventually appear,
  regardless of who signed the commit that carried it.

Net: the missing signatures matter at exactly one moment, update time, and this
plan already concentrates all scrutiny on that moment. The quarantine plus
recipe-diff review is the compensating control. If provenance hardening ever
lands upstream (a revived RFC 100, sigstore-style attestation), adopt it; until
then this is the honest posture, not a solved problem.

## Execution phases

Independent of Part 1's phases; U0 can start immediately, and U0 alone is a large
fraction of the value.

The phases are now the Airlock build plan. **Status 2026-08-09: U1-U4 LANDED in one
pass** (`modules/features/security/airlock/`, wired in `modules/hosts/nixos-scepter.nix` as
`my.security.airlock.enable`), building green. Implementation notes where the build
deviated from or sharpened the plan text, on the record:

- **U0, the habit (no infrastructure, interim): SUPERSEDED at landing.** U1 shipped
  before the first manual cycle, so the branch-and-read habit starts as `airlock
  pull` rather than raw git plumbing.
- **U1, the `airlock` core CLI (LANDED):** pull / status / report / apply / rollback
  (plus `discard` for housekeeping) over the planned primitives. `pull` works in a
  throwaway `git worktree` so the primary checkout and its concurrent agent sessions
  are never disturbed; candidates branch from main and the built closure is
  GC-rooted under `~/.cache/airlock` so the weekly GC cannot collect a quarantining
  candidate. The recipe diff caps at 150 KB (a nixpkgs bump cascades through every
  derivation; the cap keeps the report readable and the agent prompt bounded). The
  scan runs vulnxscan over the candidate AND the running system, so the report shows
  fixed-by-update as well as dragged-in. `apply` refuses unless the primary checkout
  is on main and clean: merging is the only accept, and a dirty tree is not the
  moment to apply.
- **U2, the agent pass (LANDED):** headless Claude Code (`claude -p`), every
  candidate without exception, fed the assembled report and the standing question.
  First reply line is a machine-parsed `VERDICT: routine|review|expedite`; verdict
  and full reasoning land in the report and the JSON sidecar. Degrades honestly to
  `agent=skipped` when the CLI is unavailable (status shows it; nothing hides).
- **U3, clocks and scheduler (LANDED):** the policy table is declared as
  `my.security.airlock.quarantine.*` and rendered to `/etc/airlock/config.json`,
  which `airlock apply` enforces: 7 days for the trusted heavily-watched inputs
  (nixpkgs, home-manager, flake-parts, import-tree, plasma-manager, sops-nix), 30
  for anything unrecognized (a brand-new input is exactly the third-party case;
  _amended 2026-09-04: the default list is now nixpkgs, home-manager, flake-parts,
  import-tree, sops-nix, and nixpak, disko and lanzaboote sit outside it_),
  per-input overrides win. Expedite is `airlock apply --expedite`: report on
  screen, typed confirmation, merge-gate rescan still runs. The weekly systemd
  user timer runs `pull --notify` unattended (user-level on purpose: builds run as
  the user and the agent pass needs the user's claude credentials). Firmware landed
  as specified: `services.fwupd` behind `my.security.airlock.firmware.enable`,
  pending updates folded into pull/status/report, `airlock firmware-apply` as the
  separate door.
- **U4, the GUI (LANDED):** a first-party Noctalia plugin in the house style
  (per-file out-of-store symlinks, jq-merge enable oneshot): a bar capsule whose
  glyph carries the worst state (idle / aging / ready / pulling / expedite /
  build-failed) and a click panel listing candidates with clocks and verdicts plus
  the three actions: Run updates (spawns `airlock pull`), Open report, Apply. The
  report and apply actions open in a ghostty terminal deliberately: apply's gates
  (rescan delta, expedite confirmation, sudo switch) need a tty, and the GUI's
  button-enabling is a courtesy while every gate stays enforced in the CLI.
- **U5, multi-machine endgame (unscheduled, unchanged):** the split-freshness
  browser input if expedites become routine; a dedicated build host with its own
  signed cache (attic or harmonia) when the flake grows more hosts, so every
  machine pulls only locally-vetted, locally-signed closures.

Remaining after landing (live verification, no code): the first real `airlock pull`
end to end (vulnxscan feed downloads, the agent pass, the branch push), the widget
appearing in the bar after a shell restart, the timer firing on its weekly schedule,
and, at the first apply, the merge-gate rescan and switch. The vulnxscan
false-positive whitelist (`modules/features/security/airlock/_outputs/whitelist.csv`, relocated
2026-08-23 when Airlock's outputs were scoped to the feature) starts absent and
gets created the first time the scanners over-report.

**Verified 2026-08-09:** the weekly timer fired and the first real pull ran end to end,
including the failure path: candidate 2026-08-09 initially FAILED to build (an
eyedropper buildEnv collision from a half-committed module move on main, not
upstream), the agent triage correctly refused to call unvetted churn routine
(`VERDICT: review`, with the observation that a rebuilt candidate deserves a fresh
clock), and discard + re-pull produced a green candidate: build=ok, agent=routine,
7d quarantine, apply opens 2026-08-16. Still unexercised: the first apply's merge-gate
rescan and switch.

**2026-08-09, the suite application (user decision): Airlock now names the WHOLE security
suite**, not just the update pipeline. Part 1's surfaces (network, USB, audit,
persistence, integrity, privacy) and the adjacent vault (sops, restic-when-enabled)
present through one window and one CLI. The network surface covers BOTH
directions: OpenSnitch outbound (visibility, never a boundary) and the system firewall
inbound (the only part that actually refuses traffic), the latter pairing the declared
opening list from `networking.firewall` against the live listening sockets so an
opening with nothing behind it, or a service the firewall is the only cover for, shows
up as the disagreement it is. What landed:

- **CLI suite surface** (suite.sh + main.sh composed with airlock.sh into the one
  `airlock` binary): `overview --json` (whole-posture snapshot; every collector
  degrades per surface — a scaffolded-off feature reads as absent, an unreadable log
  says so), `events --json [--days N]` (merged security record: USB arrivals,
  unmatched outbound connections, persistence-alert firings, integrity failures,
  LAUREL-flagged persistence/module events; journald's byte-array MESSAGE shape
  normalized), `config get/set` (the CURATED toggle set only: opensnitch.mode,
  usbguard.mode, quarantine.trustedDays — each one declarative line in the host
  config, edited with the diff on screen, tty confirm, switch-before-commit so a
  broken eval never lands, then commit + push), `gui` (launches the window).
- **The application** (app/ beside the module): a standalone Quickshell window —
  sidebar of surfaces with live health dots, one page per surface, all data from
  `overview`/`events` on a 30s timer, all actions spawning the same CLI (gated ones
  in a ghostty tty; the face-not-brain rule is unchanged). Themed live from
  Noctalia's colors.json tokens. Stack decision on the record: GTK/Python rejected
  (a new language in the repo), HTML-in-browser rejected (a localhost control
  channel bolted onto the security suite is the wrong shape), Electron/Tauri
  rejected (closure weight); Quickshell QML chosen because the desktop already runs
  the engine and QML's logic language is JavaScript.
- **Audit read access made declarative** (auditd.nix): laurel `read-users` plus
  tmpfiles ACLs give the operator user read on /var/log/laurel, so the app's
  audit surface works without sudo. Within the accepted user≈root posture from the
  endpoint plan.

**2026-08-09, fresh-eyes review of the application. Six findings, all fixed:**

1. **The observability tool was poisoning its own evidence.** Collecting one snapshot
   cost 258 execve syscalls (strace-measured), auditd logs every exec *including
   failed PATH lookups*, and it polled forever while open — making it one of
   the largest continuous noise sources in the very LAUREL log its Audit page reads.
   Fixed by batching: the whole systemd surface in two `systemctl show` calls instead
   of ~30, config in one jq instead of one per key, /proc read with shell builtins,
   no per-section revalidation, and `persistence-report` using parameter expansion
   instead of a `basename` fork per file. 258 → 170 full, ~39 for the fast tier.
2. **The flight recorder held SIX MINUTES.** Measured across all 11 generations:
   27,036 execve records against 2 persistence records, rotating 50 MB in 5m43s. A
   recorder whose window is shorter than the time it takes to notice a problem
   answers no question. The audit rules themselves were verified correct (a probe
   write to a watched path produced exactly one `key:persist` record). Budget raised
   to 16 × 64 MB (~1 GB) behind new `my.security.auditd.laurel.{rotateSize,
   generations}` options. Narrowing execve stays the next lever if that is not enough.
   **Takes effect at the next reboot**, not at switch: auditd refuses manual restarts
   (`RefuseManualStop`), so the running laurel keeps the config it started with. That
   is the same reboot that lets laurel apply `read-users` itself and makes the
   `laurel-acl-migrate` path/service pair removable.
3. **The audit event feed could never fire.** It parsed a 2 MB tail of the newest
   generation only — a window of seconds, given the exec volume — so the rare records
   it wanted were always already rotated past. Now grep-prefiltered across every
   surviving generation, so jq only ever sees the needles.
4. **Nothing was live.** 30s polling for everything, mic included. Now event-driven:
   `pw-mon` drives the microphone (verified: LIVE with the holding process named,
   ~1s after the capture starts, and clear ~1s after it stops) and a `journalctl`
   follow on the security units drives events and the fast tier. Polling is the
   safety net only (8s fast, 45s full, 20s camera fallback, since a direct
   /dev/video* open never touches the PipeWire graph).
5. **`airlock gui` was not idempotent** — a second launch gave a second window with no
   way to tell them apart. Now raises the existing one, using Quickshell's own
   instance registry (`qs -c airlock list`); a `pgrep -f` also matches any
   shell that merely mentions the command line, including the check itself.
6. **One malformed collector blanked the whole window**, because every section fed a
   single `jq --argjson` and an empty argument aborts the assembly. Sections now fall
   back per-section, with one validity gate that emits a snapshot *saying* it failed
   rather than nothing at all.

Also added, on the "it should feel like an application" note: keyboard control (Esc
quits — deliberately quits rather than hides, since a windowless instance would leave
`airlock gui` with nothing to raise; Ctrl+R, 1-9, j/k), an error banner, a
stuck-collector watchdog, and partial-snapshot merging so a fast tick never blanks a
slow page.

**2026-08-09, quality pass. The window became an application rather than a readout:**

- **Reports open in the window.** The candidate report is ~2,000 lines and 200 KB,
  and the section that actually has to be read (the recipe diff) sits a thousand
  lines down. It is now split on its own headings into a navigable reader, rendering
  only the selected section, with the terminal still one button away.
- **An explanation on every surface.** `app/Docs.qml` holds every piece of copy,
  reached by an info dot next to the thing it explains, on card headers and on the
  individual rows that use jargon (quarantine, expedite, agent verdict, the
  advisories delta, the USB ladder, log-only versus prompt, declared versus
  undeclared, retention, and the rest). The reasoning from both plan documents now
  lives in the tool, not only in this file.
- **Modals with a stack.** Explanations, the report, and a confirmation in front of
  anything that changes the machine. The confirmation states what will happen and
  shows the exact command before the terminal opens, where the real gate still is.
  Escape peels one layer and only quits once nothing is open.
- **Generations are first-class.** `airlock generations` lists every bootable past
  state, read from the profile symlinks rather than `nixos-rebuild list-generations`,
  which wants a lock and therefore root for a read-only question. Rolling back to a
  chosen generation is now an action, not just "back one".
- **Naming and layout.** Parentheticals moved out of labels into the explanations
  ("Firmware", not "Firmware (separate door)"). Cards stop at a readable measure, so
  a key and its value no longer sit a hand's width apart and read as broken tab
  spacing. Disabled controls keep a legible label and a visible fill. The current
  sidebar item gets an accent bar. Markdown artefacts are gone from rendered prose.

**Quickshell trap, on the record:** never put an opening brace in a comment ABOVE
`pragma Singleton`. The pragma is found by a naive scan that stops at the first
brace, so a brace in a leading comment makes the file register as an ordinary
component instead of a singleton. There is no error at any stage, including
`qmllint`: the type simply resolves to an object with none of its properties and
every binding against it fails at runtime. A header that described a data shape with
braces cost an hour to find.

## Performance

Zero on the running system. Builds happen in the background on a timer against a
branch; scans read the store; nothing changes until merge + switch. The only cost
is disk for candidate closures (bounded, GC-able) and the human minutes to read
one report per cycle, which is the entire point.

## Sources

- Part 1 threat record (`2026-08-08_endpoint-security-plan.md` sources): the npm
  worm timeline, PyPI/AUR incidents, and yank-latency evidence behind the
  quarantine window.
- [sbomnix / vulnxscan](https://github.com/tiiuae/sbomnix); [vulnix](https://github.com/nix-community/vulnix); [grype](https://github.com/anchore/grype); [osv-scanner](https://github.com/google/osv-scanner); worked example of scanning a running NixOS system: [neal.codes, Oct 2025](https://neal.codes/blog/2025-10-13-vulnerability-scan-current-nixos-system/).
- Cache and lock trust: [garnix, Stop trusting Nix caches](https://garnix.io/blog/stop-trusting-nix-caches/).
- Cooldown-as-defense precedent: [pnpm supply-chain settings](https://pnpm.io/supply-chain-security) (`minimumReleaseAge`), the same mechanism generalized here to the whole OS.
- [xz backdoor timeline](https://en.wikipedia.org/wiki/XZ_Utils_backdoor): the bounding case for what review-and-quarantine cannot catch.
- [RFC 100, mandatory commit signing](https://github.com/NixOS/rfcs/pull/100): the signing gap's paper trail; [nix-diff](https://github.com/Gabriella439/nix-diff): derivation-level recipe diffing.
