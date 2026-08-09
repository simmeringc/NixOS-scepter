# update-security-plan_08-08-26.md: update security plan (part 2)

_Snapshot: 2026-08-08. Status: agreed plan, not yet executed. Part 2 of the security
plan: `endpoint-security-plan_08-08-26.md` is Part 1 (posture); this is the update
lifecycle (how third-party code is allowed onto the system over time). Part 1's
threat model motivates everything here: the documented attacks arrive as package
updates._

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
   generation-preserving by design, README §9). "Last known good" is not a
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
| Browser + extensions | Chrome auto-updates itself is off (it is nixpkgs-pinned here), but **extensions auto-update from the Chrome Web Store** | residual accepted channel; mitigation is a minimal extension list (today: Bitwarden only). Extension additions are config changes and get reviewed as such |
| Firmware | fwupd from LVFS | vendor-signed, deliberate `fwupdmgr update` |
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
| TUI to review and accept | **the pull request is the TUI**, at first: diff, report, release notes, scan results in one reviewable place; merge is the accept button, and nothing reaches the system until merged. A bespoke TUI can sit on top later; it is presentation, not architecture |
| Quarantine per SBOM, default 14 days | quarantine per **flake input** (the Nix-shaped unit), policy table below; the candidate branch must age N days before merge |
| Day-14 recheck against multiple APIs | the merge gate reruns vulnxscan: CVE feeds move, and what was clean at day 0 may be flagged by day 14. That delta is the entire point of quarantine |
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
| nixpkgs, home-manager, flake-parts, import-tree | 14 days | large, heavily-watched projects; the window lets the ecosystem catch what scanners cannot |
| Third-party app flakes and pinned-hash fetches (Noctalia plugins, Buzz .deb, future inputs) | 30 days, plus actually reading the upstream diff | small projects, few eyes, the AUR-attack shape from Part 1's threat model |
| Security expedite lane | same day, after scan + report review | see below |

**The expedite lane, because quarantine has a cost.** Freshness is itself a
security property: browser and critical-CVE fixes ride the same nixpkgs bumps we
are deliberately delaying, and holding a browser 0-day fix for 14 days is a worse
trade than taking it early. So a candidate carrying a fix for an actively
exploited or critical CVE in exposed software (browser first of all) can jump the
queue: pipeline runs in full, human reads the report, merges same-day with eyes
open. nixpkgs is all-or-nothing per lock revision, so jumping the queue takes the
whole bump; the surgical alternative (a second, always-fresh nixpkgs input pinned
just to the browser package, quarantining everything else) is a known pattern and
stays in the back pocket unless expedites become frequent.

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

- **U0, the habit (no infrastructure):** updates happen only via a branch:
  `nix flake update` on `updates/<date>`, build, `nvd diff`, read, merge, switch.
  Weekly-or-monthly cadence. This promotes the recommendations-backlog cadence
  item and ends indiscriminate pulling on day one.
- **U1, automation:** a systemd timer (or scheduled agent) produces the candidate
  branch: update, build, manifest, report skeleton, push. Human time drops to
  reading and merging.
- **U2, scanners:** sbomnix + vulnxscan (vulnix, grype, osv-scanner) wired into
  the report and rerun at the merge gate; whitelist file for the Nix-patched
  false positives.
- **U3, triage agent + policy:** the AI report (release notes, commit ranges,
  anomaly flags, and the nix-diff recipe scan with the two-line rule) lands on
  the branch automatically; the quarantine policy table becomes a small config
  the automation enforces (a merge check that knows each input's clock). No
  off-the-shelf recipe-red-flag scanner exists as of this writing; nvd, nix-diff
  and the scanners are the primitives and the agent is the missing glue.
- **U4, expedite lane formalized:** the criteria above written into the policy
  config; optionally the split-freshness browser input if expedites become
  routine.
- **U5, multi-machine endgame (unscheduled):** when the flake grows more hosts, a
  dedicated build host with its own signed cache (attic or harmonia), so every
  machine pulls only locally-vetted, locally-signed closures; a real TUI over the
  report DB if the PR view ever feels lacking.

## Performance

Zero on the running system. Builds happen in the background on a timer against a
branch; scans read the store; nothing changes until merge + switch. The only cost
is disk for candidate closures (bounded, GC-able) and the human minutes to read
one report per cycle, which is the entire point.

## Sources

- Part 1 threat record (`endpoint-security-plan_08-08-26.md` sources): the npm
  worm timeline, PyPI/AUR incidents, and yank-latency evidence behind the
  quarantine window.
- [sbomnix / vulnxscan](https://github.com/tiiuae/sbomnix); [vulnix](https://github.com/nix-community/vulnix); [grype](https://github.com/anchore/grype); [osv-scanner](https://github.com/google/osv-scanner); worked example of scanning a running NixOS system: [neal.codes, Oct 2025](https://neal.codes/blog/2025-10-13-vulnerability-scan-current-nixos-system/).
- Cache and lock trust: [garnix, Stop trusting Nix caches](https://garnix.io/blog/stop-trusting-nix-caches/).
- Cooldown-as-defense precedent: [pnpm supply-chain settings](https://pnpm.io/supply-chain-security) (`minimumReleaseAge`), the same mechanism generalized here to the whole OS.
- [xz backdoor timeline](https://en.wikipedia.org/wiki/XZ_Utils_backdoor): the bounding case for what review-and-quarantine cannot catch.
- [RFC 100, mandatory commit signing](https://github.com/NixOS/rfcs/pull/100): the signing gap's paper trail; [nix-diff](https://github.com/Gabriella439/nix-diff): derivation-level recipe diffing.
