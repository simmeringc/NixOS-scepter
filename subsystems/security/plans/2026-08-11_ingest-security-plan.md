# 2026-08-11_ingest-security-plan.md: data ingest security plan (part 3)

_Snapshot: 2026-08-11, revised 2026-08-16 after the first real run, amended 2026-08-23 (Airlock renamed security-manager; old name kept below as history). Status: **I0 and I2
IMPLEMENTED** (staging directory, scanner toolchain, sandbox); I1, I3, I4 unbuilt. Part 3
of the security plan: `2026-08-08_endpoint-security-plan.md` is Part 1 (posture),
`2026-08-08_os-update-security-plan.md` is Part 2 (the update lifecycle),
`2026-08-16_app-sandboxing-plan.md` is Part 4 (application confinement). This is the data
lifecycle: how a personal file corpus is allowed onto this system. Part 2 built a door
for third-party **code**; the same metaphor, tooling, and CLI now get a door for
**data**. The occasion is the one-time migration, but the door outlives it._

_**Read "What the first real run changed" before trusting anything below it.** Several
of this document's founding assumptions were wrong, and the corrections are load-bearing:
the corpus is not on a Mac, it is not reached over the network, and promotion cannot use
`rename(2)`._

_Name map, 2026-09-04 (the rename of 2026-08-23, applied to every old name below):
`security/airlock/ingest-scan.nix` -> `security/security-manager/ingest-scan.nix`;
`my.security.airlock.ingest.{skipPaths,skipTrees,canaryPaths}` ->
`my.security.manager.ingest.{skipPaths,skipTrees,canaryPaths}`; `airlock-ingest-sandbox` /
`-signatures` -> `security-manager-ingest-sandbox` / `-signatures` / `-watchdog`;
`airlock-pull` -> `security-manager-pull`; `/var/lib/airlock/ingest` ->
`/var/lib/security-manager/ingest`; `security/airlock/_outputs/ingest/` ->
`security-manager/_outputs/ingest/`._

## What the first real run changed

Written 2026-08-16, after building I0 and I2 and scanning a real corpus. Everything in
this section supersedes the sections below it where they disagree.

### Four founding assumptions were wrong

**The source is not a Mac reached over Tailscale.** It is a Samsung T7 Shield, an
external SSD, plugged into this machine. The corpus transited both a Windows PC and a
Mac before landing there, which is why it carries `$RECYCLE.BIN` and `.fseventsd` in the
same directory tree. There is no network transfer stage, and Day 1's `rsync` step in
"Using it" below never happens.

**Promotion cannot use `rename(2)`.** The whole space budget rested on staging and
destination sharing one filesystem. The corpus lives on exFAT and the destination is
ext4, so promotion is a real copy no matter what. The `EXDEV` experiment that justified
rejecting a `noexec` staging mount is still correct and now also irrelevant. _Amended
2026-09-04: since the 2026-09-03 reinstall the root is btrfs with `/home` on its own
subvolume, so `/var/lib` -> `/home` is `EXDEV` regardless of the source: a copy either way._

**Staging is not needed at all for this batch.** The staging directory existed to keep
files somewhere nothing auto-indexes. A read-only mount of the source achieves that for
free, with a stronger property: the source is immutable during review and costs zero
bytes. Scan in place, copy only what is approved. `/var/lib/airlock/ingest` still exists
and is still correct for the general case; it held 8 KB during this run. _Amended
2026-09-04: that directory did not survive the 2026-09-03 reinstall; the state directory is
`/var/lib/security-manager/ingest` (`ingest-scan.nix`), created that day._

**The corpus is 1.58 TB, not 400 GB**, against 645 GB free. It never fit. That alone
kills stage 1 of the pipeline as written.

### The lesson that cost the most: bucket by magic, not by name

The plan says this in one line and it turns out to be the whole game. Extension-based
filtering was wrong three times in a single session, each time in a way that let
excluded content back in:

| Excluded by | What slipped through |
|---|---|
| `*.eml`, `*.mbox` | **23,616 mail files** with no mail extension, 23,606 in one directory |
| `*.md` | the same notes as `.csv` and `.db` exports sitting beside them |
| document extensions | Scrivener manuscripts, and `documents/` holding personal records |

Only `file(1)` magic found the mail. The fix is structural, not a longer extension list:
**cut by tree as well as by format, then re-verify with magic afterwards.** A scope
decision that has not been checked against magic is a guess.

The corollary bit too: a scan set built one way and a scanner config built another will
drift. The gitleaks allowlist and the file list were separately constructed, and gitleaks
was consequently pointed at the whole corpus including the mail that had been excluded
from everything else. `my.security.airlock.ingest.skipPaths` now feeds both.

### The scanners are the attack surface, and the sandbox is the deliverable

`airlock-ingest-sandbox` is the part of I2 worth keeping. It runs any scanner with the
batch bound read-only at `/batch`, `--unshare-all` (no network, own PID/mount/user
namespace), a wall-clock timeout and a `MemoryMax` scope. Verified on this machine, not
assumed:

- `curl` inside exits 6, cannot resolve DNS. Loopback is the only interface.
- `/home` does not exist inside. Not denied: absent.
- Writes to `/batch` fail with `EROFS`; writes anywhere else land on tmpfs and are gone
  when the process exits.
- `/nix/store` is bound read-only; the same file has the same inode inside and out, so
  nothing is copied. A scan consumed 36 KB of disk, all of it log.

Three implementation traps, all found by running it rather than by reading it:

1. **PATH does not survive.** A bare `clamscan` will not resolve inside. Resolve the
   command on the host first, and do **not** `realpath` it: coreutils is one multi-call
   binary behind a symlink per applet, so resolving collapses `touch` to `coreutils` and
   the tool loses its own name from `argv[0]`. Bind the system profile instead.
2. **`/etc` is not there.** A config referenced as `/etc/airlock/gitleaks.toml` is a
   symlink into `/etc/static` on NixOS and resolves to nothing inside. Bind the store
   path directly.
3. **The memory cap must be a cgroup, not an rlimit.** Go binaries (gitleaks, trufflehog)
   reserve enormous virtual address space at startup and die instantly under `ulimit -v`.

### Two tiers, because "scanning" means two different things

The plan treats the agent pass as a stage. In practice the useful distinction is what
reads the *bytes* versus what reads the *findings*, and it is a privacy boundary rather
than a security one:

- **Local tools read everything in scope.** clamav, gitleaks, yara, `file`. They run on
  this machine with no network and emit verdicts. Nothing leaves.
- **The agent reads almost nothing.** Only files a tool flagged, plus the handful of
  always-read items (git hooks, plugin manifests). For the run below that was ~1.1 GB of
  code out of 1,580 GB, containing no photos, mail, documents or notes by construction.

Scoping the *scan* by the privacy tier is a mistake, and one this session made: local
tools reading a file costs nothing, so restricting them buys nothing. Restrict what
enters an agent's context, and let the tools see what they need to.

### Findings are PII even when redacted

Scan output names paths, and paths carry client names, a legal-evidence directory, and
personal folder names. This repo is public. `subsystems/security/outputs/` therefore gitignores run
contents and commits only a path-free `SUMMARY.md` per run. Note the gitignore shape:
excluding `*/` stops git descending into the directory at all, so the `!*/SUMMARY.md`
re-include silently fails. Exclude `*/*`.

### The corpus, measured

1.58 TB, 650,273 files, 19 top-level categories. Three quarters of the file count is not
real data:

| | Files | Note |
|---|---|---|
| macOS AppleDouble `._*` | 336,102 | 52% of all files, 1.4 GB. Delete, do not scan |
| git object stores | 33,695 | zlib blobs |
| Build caches (Rails, Cargo, Parcel) | ~6,500 | regenerate on demand |
| Compiled bytecode | 8,211 | |
| Inert media | 102,464 | 1,326 GB, 84% of the bytes |

After exclusions the scan set was **93,896 files, roughly 6% of the bytes**. The
inversion is the point: the big things are inert and the risky things are small.

Findings before the scanners even ran, from typing and the path sweep alone: **17,150
files that execute by magic** (8,630 Python, 4,826 Ruby, 1,088 PHP, 864 Mach-O, 531
Windows DLLs, 690 shell), **952 active-content items**, **38 git repositories**, and
**57 non-sample git hooks, all of them in `business/`** rather than in the dev trees
where they were expected.

### The gap this run exposed, which is not an ingest problem

The largest single risk in the corpus is **9 Obsidian vaults carrying 67 community
plugins, 131.5 MB of JavaScript that executes on vault open** with full Node and network
access, including `obsidian42-brat` (installs plugins from arbitrary GitHub repos,
bypassing community review), `templater` and `dataview` (both execute JavaScript from
note content). The plan's active-content list does not mention Obsidian at all.

Excluding `.obsidian/plugins/` and `.obsidian/themes/` from the import is the cheap fix
and it is the right one. But the general case, a desktop application running unreviewed
third-party code with unrestricted access to `$HOME`, is not something an ingest door can
solve. That is Part 4.

## The question

The files are mine, they come off my own Mac, and the odds any of them are
deliberately malicious are close to zero. So what is this for?

Two honest answers. First, "my own files" is a claim about the files I remember, and
a decade of accumulation contains a long tail I do not remember: a Downloads folder,
old client work, archives inside archives, projects cloned from GitHub in 2019 and
never read since. Second, and more to the point, the danger in a bulk import is not
that a file is malicious. It is that **the act of importing changes what runs**. A
corpus that was inert on the Mac becomes live the moment a Linux tool opens it,
indexes it, thumbnails it, or the moment I open a project directory in an editor that
runs its workspace config. The risk is not the bytes. It is the bytes meeting the
machinery.

That reframing sets the whole design: this pipeline is much less an antivirus and much
more a **staging discipline with an inventory**, and the single highest-value control
in it is not a scanner. It is that nothing lands where something automatically reads
it until I have said so.

## What actually threatens this import

Ranked by likelihood of causing real harm, not by how alarming they sound. Part 1
established that commodity malware is not the Linux desktop threat and that the
developer supply chain is; a bulk import does not change that conclusion, it just
delivers the supply chain in one truckload.

1. **Code projects that execute when opened.** The whole risk, concentrated. A
   `.git/hooks/pre-commit`, a `package.json` with `postinstall`, an `.envrc` that
   direnv offers to allow, a `.vscode/tasks.json` or `.zed/` task that runs on open,
   a `Makefile` run without reading. Part 1 Layer 5 already sets npm and pnpm
   `ignore-scripts`, which covers *installs*. It does nothing here: a `node_modules/`
   rsynced in already contains its artifacts, so there is no install for
   `ignore-scripts` to intercept. The payload arrives pre-built.
2. **Secrets riding along.** `~/.ssh`, `~/.aws/credentials`, `.env` files, tokens
   pasted into notes. Low drama, high consequence, and worse here than on the Mac
   because agents range over `$HOME` in this workflow and this repo is public. The
   tool is already in the repo: gitleaks, armed as a pre-commit hook by `dev/git.nix`.
   It just needs pointing at the corpus instead of the diff.
3. **Automatic parsers.** Land files where Dolphin's thumbnailers render them, Baloo
   indexes them, Immich ingests them, or Syncthing replicates them, and untrusted media
   hits image and video parsers with no decision from me. The thumbnailer named here was
   tumbler until the Thunar -> Dolphin swap; the KIO equivalents (`kio-extras`,
   `ffmpegthumbs`, `kdegraphics-thumbnailers`) took the job over unchanged, and Baloo
   added a second parser that walks `$HOME` on its own schedule rather than on a click. This is the one scenario where an ordinary
   photo is genuinely a risk, and it is entirely a function of *where the file lands*,
   which makes it the cheapest thing on this list to eliminate.
4. **Carrier malware.** Windows and macOS payloads, inert here, that I would later
   re-share: an old `.dmg`, a docx with a macro, a PDF with `/OpenAction`. This is
   exactly the case Part 1's skip table carved out: "one-shot `clamscan` in a
   container if a file is ever bound for a Windows machine."
5. **Prompt injection into the reviewing agent.** The design below puts an agent in
   the loop, and the corpus contains tens of thousands of markdown notes. Those notes
   are untrusted text. An agent reading them with write access and credentials is a
   confused deputy. This is a design constraint, addressed structurally below, not a
   footnote.
6. **Transfer corruption that is not security at all.** macOS stores filenames as
   NFD, Linux does not normalize, so accented names arrive looking correct and failing
   lookups. APFS is case-insensitive and ext4 is not, so `Readme.md` and `README.md`
   collide silently. AppleDouble `._*` forks, `.DS_Store`, and extended attributes
   come along with `rsync -X`. None of this is an attack and all of it will cost
   hours if it is not handled at ingest.

## Where untrusted data enters this system

The Part 2 channel table, redrawn for data rather than code.

| Channel | What | Control today |
|---|---|---|
| Bulk migration | the Mac corpus: media, notes, documents, projects, archives | none. **This plan's subject.** |
| Browser downloads | ad hoc files into `~/Downloads` | none beyond habit |
| Email attachments | Thunderbird | none beyond habit |
| USB mass storage | removable media | USBGuard, currently `observe` (logs, does not block) |
| Syncthing | phone pairing: notes and the KeePassXC db | trusted peer, but a trusted peer is still a channel |
| Immich | photo ingest | consumes whatever it is pointed at |
| `git clone` | source trees | Part 2 territory; the code door, not this one |

The first row is nearly all of the bytes and nearly all of the one-time risk. Rows two
through four are the permanent trickle, and a migration tool that does not also serve
them will be used once and abandoned. Both cases are in scope.

## Why this is a different door from the update door

Airlock's update door is built for a small, homogeneous, recurring change: one lock
bump, a few thousand derivations, one verdict, one button, once a week. Data inverts
every one of those properties. The batch is enormous, wildly heterogeneous, arrives
once, and cannot produce one verdict because half of it is photographs and half of it
is executable projects.

So the ingest door reuses Airlock's architecture (collectors produce evidence, an
agent produces a verdict, a human presses the only button that moves anything) and
changes the unit of decision. Part 2's unit is the **candidate**. Part 3's unit is the
**batch**, and within a batch, the **cluster**. Getting the cluster right is the
entire user-experience problem, and it is treated as a first-class design constraint
below rather than as presentation.

## The machine's constraints, which shape the design

Measured 2026-08-11, not assumed.

- **Space.** Root is a single 930 GB ext4 volume with **734 GB free**; `$HOME` is
  34 GB. A 400 GB import fits once. It does not fit twice. Any design that stages a
  copy and then copies again to promote is dead on arrival, and would also spend an
  hour of disk I/O doing it.
- **Same filesystem, therefore rename.** `/var/lib` and `/home` are both on
  `/dev/nvme1n1p2`. Promotion can be `rename(2)`: instantaneous, atomic per entry, no
  second copy. This is the fact the whole space budget rests on.
- **A `noexec` staging mount would break exactly that, and is therefore rejected.**
  Verified by experiment on this machine, not inferred: `rename()` from a bind-mounted
  view to a path outside that view fails with `EXDEV`, "invalid cross-device link",
  even though both are the same ext4 device, and `mv` then silently falls back to
  copy-and-unlink. A `noexec` staging bind mount would convert every promotion into a
  full copy of the batch. It also buys very little: `noexec` stops `./binary`, and
  stops nothing about `bash script.sh`, `python x.py`, or an editor task, which is
  the actual threat. The replacement is stronger and free: **files arrive with no
  exec bit at all** (`rsync --chmod=D755,F644`), the inventory flags any that somehow
  have one, and the property persists after promotion instead of evaporating with the
  mount. Code projects get their exec bits back from git, which tracks the mode, with
  a `git checkout .` in the promoted repo.
- **No separate ingest uid, deliberately.** A dedicated unprivileged user is the
  textbook answer and it is wrong here. Only `nixos-rebuild` is NOPASSWD
  (`base/users.nix`), so every ingest command would prompt for a password, and Part 1
  already accepts a `user ≈ root` posture on this single-operator box. The separation
  would add friction to every command in exchange for protection the threat model does
  not claim. What actually matters, staging outside `$HOME` so nothing auto-indexes
  it, is achieved with a tmpfiles-owned directory and costs nothing.
- **Throughput.** 8 cores / 16 threads (Ryzen 7 9800X3D), 30 GB RAM. Hashing with
  `b3sum` is read-bound on NVMe, so the corpus hashes at roughly disk speed.
  `clamscan` is the opposite: single-threaded throughput is conventionally in the tens
  of MB/s, so scanning 400 GB serially is a multi-hour to multi-day job. This is the
  constraint that forces bucket-aware scanning below. Numbers to be measured for real
  at I1 rather than trusted from this paragraph.

## The pipeline

One batch, end to end. Every stage is idempotent and keyed by content hash, so an
interrupted stage resumes rather than restarts. That is a hard requirement, not a
nicety, when a stage can run for an hour.

0. **Do not transfer it.** The cheapest scanner is an exclude list. Before anything
   else, an `--exclude-from` file drops `*.app`, `*.dmg`, `*.pkg`, `.Trash`,
   `Library/`, `node_modules/`, `.DS_Store`, `._*`, and Time Machine remnants. This
   removes most of the useless bytes and a large share of the risk before a single
   file exists on this machine, and it is the one control with a negative cost.
1. **Land cold.** `rsync -a --no-xattrs --no-perms --chmod=D755,F644` over Tailscale
   into `/var/lib/airlock/ingest/<batch>/` (now `/var/lib/security-manager/ingest/`).
   Outside `$HOME`, so Dolphin's thumbnailers,
   Baloo, Immich, Syncthing, restic, and any agent's default working set never see it. Resumable and
   checksummable, so an interrupted transfer costs minutes. Wired ethernet, not wifi:
   at gigabit a 400 GB batch is roughly an hour, and wifi turns that into a day.
2. **Inventory.** Walk the batch and record per entry: BLAKE3 hash, size, mtime,
   `file(1)` magic type (batched through `file -N -f -`, one process for the whole
   list, because a fork per file is the difference between minutes and hours),
   extension, exec bit, symlink target, and whether magic disagrees with extension.
   Output is `manifest.jsonl`. It does quadruple duty: dedup index, proof the transfer
   completed, input to every later stage, and the artifact that lets the Mac copy be
   deleted with evidence rather than hope. Duplicate byte mass is reported here, which
   on a 734 GB budget is worth real money.
3. **Bucket by magic, not by name.**

   | Bucket | Contents | Treatment |
   |---|---|---|
   | inert media | jpeg, png, mp3, mp4, and friends | auto-pass by rule, no AV, no agent |
   | notes and text | md, txt, org | gitleaks + trufflehog; no execution risk |
   | documents | pdf, docx, xlsx | `olevba` / `oleid` for macros; PDFs checked for `/OpenAction`, `/JS`, `/Launch`, `/EmbeddedFile` |
   | code projects | anything containing `.git` | the high-risk bucket; active-content sweep below |
   | archives | zip, tar, 7z, dmg | listed before extraction, refused on `../` or absolute symlinks |
   | binaries | ELF, Mach-O, PE, pkg | quarantine by rule; almost nothing here should be wanted |
   | unknown / mismatched | magic disagrees with extension | always flagged |

   **Inert media auto-passing is a security decision, not a shortcut.** It is most of
   the bytes and approximately none of the risk, and a pipeline that makes the safe
   99% expensive is a pipeline that gets bypassed on a busy day. Trust must be cheap
   where risk is low or the door stops being used.
4. **Scan.** Each scanner writes findings; none of them decides anything. All run
   inside rootless Podman or `bwrap` with the batch mounted read-only, no network, a
   memory cap, and a timeout. That sandbox matters most for ClamAV, which is a parser
   eating attacker-controlled files and which shipped 14 parser CVEs between March and
   August 2026. It runs **one-shot per batch and only over the non-media buckets**,
   parallel across cores; no daemon, no freshclam service, nothing resident. That is
   Part 1's skip-table exception used exactly as written. Alongside it: `yara` with a
   small curated ruleset, `gitleaks` and `trufflehog` for secrets, and the
   **active-content sweep**, which is the highest-value scanner here because nothing
   off the shelf does it: non-sample `.git/hooks/*`, `package.json` pre/post/prepare
   scripts, `setup.py`, `.envrc`, `.vscode/tasks.json`, `.zed/`, `.desktop` files with
   `Exec=`, LaunchAgents and plists, crontabs, systemd units, and every file carrying
   an exec bit.
5. **Cluster.** Findings are grouped into decidable units before any human or agent
   sees them: by finding type, directory, and shape. "412 exec-bit files under
   `Projects/old-site/node_modules/.bin`" is one decision, not 412. This stage is the
   difference between a usable tool and an unusable one, and it is where the effort
   goes.
6. **Triage (the agent layer).** Same contract as Part 2's U2 pass, with one addition
   that matters. The agent receives `manifest.jsonl` summaries, the scanner findings,
   the clusters, and bounded excerpts of flagged items (the actual text of a
   postinstall script, the first 2 KB of an unknown file), capped the way `pull` caps
   its recipe diff at 150 KB. It runs headless, with no write tools, no network, and
   the batch mounted read-only. Every excerpt is wrapped in an explicit untrusted-data
   delimiter. Output mirrors `pull`'s machine-parsed first line: `VERDICT:
   allow|quarantine|ask` per cluster, with reasoning.

   **The rule floor: the agent can lower a verdict, never raise one.** If a
   deterministic rule says a Mach-O binary is quarantined, no agent output can promote
   it; the agent can only add reasoning for the human, or push a cluster further down.
   This is what makes the injection risk structural rather than a matter of prompt
   wording: text hidden in a note cannot argue a binary onto the disk, because the
   floor is not agent-controllable. The agent's real job is the ambiguous middle no
   scanner can rule on, "this project's postinstall curls a URL, is that normal for
   this project", and "these 400 files are a Downloads folder of installers that were
   never opened, quarantine the lot".
7. **Review.** The human sees clusters, verdicts, and reasoning, and overrides
   exceptions. Design goal, stated so it can be tested at I1: **fewer than 30
   decisions for a 400 GB import.** If the first real run needs 300, the clustering
   is wrong and gets fixed; the number is the acceptance criterion for the feature.
8. **Promote.** `airlock ingest apply` is the only thing that moves data. It renames
   approved entries to their destination (instant, same filesystem), normalizes NFD
   to NFC with `convmv`, deletes `._*` and `.DS_Store`, reports case collisions rather
   than silently clobbering, keeps exec bits off outside approved code batches, and
   writes the batch report to `modules/features/security/airlock/_outputs/ingest/<batch>.md` (path
   updated 2026-08-23 with the Airlock output relocation), committed and
   reviewable exactly like an update candidate. Quarantined clusters stay in staging.
9. **Verify, then delete the source.** Re-hash the promoted tree against the manifest
   and report any mismatch. Only after this passes is the Mac copy safe to delete, and
   only now do Immich, Syncthing, and restic get pointed at the destination.

## Batch policy

The unit of work. Batches are cut by **category, not by size**, because review effort
scales with variety rather than bytes.

| Batch | Rough share | Decisions expected | Notes |
|---|---|---|---|
| `media` | most of the bytes | 1 | auto-pass by rule; promote on day one and start using the machine |
| `notes` | small | 2-5 | secret scan is the point; watch the Syncthing folder, see below |
| `documents` | small | 2-5 | macro and PDF active-content findings |
| `archives` | varies | 5-10 | mostly quarantine; unpack later, individually, on purpose |
| `projects` | small bytes, most of the risk | 10-20 | the long tail; one cluster per project |
| `misc` | the Downloads-folder shape | 1-5 | default quarantine, promote by exception |

Cutting the corpus this way means the 300 GB of photographs is one decision made on
day one, and the fifty megabytes of old code gets the attention it actually deserves.
It also means a problem in one batch never blocks the others.

Two operational warnings that belong here rather than in a footnote. **Do not promote
the notes batch into the Syncthing folder** without checking what it will do to the
phone. And **leave restic disabled until promotion works**, or the first snapshot is
several hundred gigabytes of unreviewed staging.

## The tool: `airlock ingest`

A third door beside updates and firmware, in the existing CLI, with the verbs already
in muscle memory.

```
airlock ingest start <label> <source>    stage a batch: rsync, inventory, bucket
airlock ingest scan <batch>              sandboxed scanners, cluster, agent triage
airlock ingest status [--json]           batches, states, live progress
airlock ingest report <batch>            the committed review
airlock ingest review <batch>            walk the clusters, set verdicts
airlock ingest apply <batch> [--only <bucket>]   promote. the only door
airlock ingest verify <batch>            re-hash the promoted tree against the manifest
airlock ingest quick <path>              one file or folder, the standing habit
airlock ingest discard <batch>           drop staging
```

Design points that are not obvious from the verb list:

- **State machine per batch**, surfaced everywhere: `staged → inventoried → scanned →
  triaged → reviewed → applied | quarantined | discarded`. Stored as a JSON sidecar
  beside the manifest, the same rebuildable-from-git shape Part 2 settled on instead
  of SQLite.
- **Long stages run as transient systemd user units** (`systemd-run --user`), not in
  the foreground. Closing the terminal or logging out must not kill a six-hour job,
  and the journal should have the log. `status` polls the unit. This mirrors the
  existing `airlock-pull` user service and is a hard requirement, not polish: the
  first time an eight-hour scan dies with a terminal, the tool is dead too.
- **Progress that means something**: files and bytes done against total, current
  bucket, running finding count, and an ETA, written to a state file the application reads
  on its timer. Not a spinner.
- **Refuse to start what will not fit.** `start` checks free space against the source
  size plus a margin and refuses rather than filling the root volume. With 734 GB free
  this is a real gate, not a formality.
- **`quick` is what keeps this alive.** After the migration, the batch machinery is
  overkill for a single download, and without a light path the habit reverts to
  dropping files in `~/Downloads`. `quick` runs the same buckets and scanners on one
  path, synchronously, in seconds.
- **Airlock page.** An `Ingest` entry in the existing sidebar (`app/shell.qml`
  `pages`, between Updates and Events), reading `airlock ingest status --json` on the
  established timer: batches with state and progress, clusters grouped by finding
  class with the agent verdict, and the actions, with promote confirmed in a ghostty
  tty like every other gated action. Face, not brain, unchanged. Every piece of jargon
  gets an info dot in `Docs.qml`, per the Part 2 quality pass. _Amended 2026-09-04: that
  app no longer exists; the target is the Security section of System Settings
  (`modules/features/desktop/system-settings/app/security/`, copy in `SecurityDocs.qml`)._

## Using it: a 400 GB migration, day by day

The part that matters most, because a pipeline nobody can drive is worse than no
pipeline. Concretely, start to finish.

**Before anything, on the Mac.** Get both machines on wired ethernet and Tailscale.
Write the exclude list. Spend twenty minutes on this: it is the highest-leverage step
in the whole process and the only one that reduces work everywhere downstream.

**Day 1, the bulk.**

```
airlock ingest start media /Volumes/Home/Pictures /Volumes/Home/Movies /Volumes/Home/Music
```

Transfers, hashes, buckets. Roughly an hour of transfer at gigabit plus a few minutes
of inventory, running as a systemd unit, so walk away. Then:

```
airlock ingest status          # media: scanned, 0 clusters flagged
airlock ingest apply media
```

Media auto-passes by rule, so this is one decision. A few hundred gigabytes are now in
place and usable, on day one, and Immich can be pointed at them. **This is deliberate:
the pipeline pays out immediately rather than holding everything hostage to the
slowest review.**

**Day 1, later: notes and documents.**

```
airlock ingest start notes ~/Documents/Notes
airlock ingest scan notes
airlock ingest review notes
```

The review surface shows a handful of clusters, and the interesting one is a secrets
finding: an old API key in a 2021 note. Decide per cluster, promote, move on. Expect
minutes, not hours.

**Day 2 through whenever: the projects.**

```
airlock ingest start projects ~/Developer
airlock ingest scan projects
airlock ingest review projects
```

This is where the tool earns its existence. Expect ten to twenty clusters: git hooks
across several repos, a set of postinstall scripts, some `.envrc` files, a pile of
exec-bit binaries in `node_modules/.bin`. The agent has a verdict and a reason on
each; the human confirms most in a second each and reads two properly. Promote the
approved projects, quarantine the rest.

**Then, and only then:**

```
airlock ingest verify media notes projects
```

Hashes match the manifest. Now the Mac copy can be deleted, with evidence.

**The standing rule after migration**, which is the answer to "what do I do instead of
just dropping data in": anything arriving from outside, a download I intend to keep, a
USB stick, an attachment, gets `airlock ingest quick <path>` before it goes anywhere
except `~/Downloads`. `~/Downloads` stays the untrusted floor of the house, excluded
from backup and from any agent's working set, and nothing is promoted out of it by
drag and drop.

## What this catches, and what it cannot

On the record, so nobody oversells it later.

- **Caught: the automatic-parser exposure.** Structural, not probabilistic. Nothing
  indexes, thumbnails, or ingests the corpus until promotion. This is the most
  valuable control in the plan and it does not depend on a scanner detecting anything.
- **Caught: secrets.** gitleaks and trufflehog over a decade of notes will find things,
  and this is likely the finding class with the highest real hit rate.
- **Flagged: active content.** Git hooks, postinstall scripts, `.envrc`, editor tasks,
  exec bits. Made visible before they are code I am about to run, which is the entire
  point.
- **Partly caught: carrier malware.** ClamAV detects on the order of 60% of commodity
  samples in the one large empirical test, weighted toward Windows signatures. Useful
  for not re-sharing something, not a guarantee, and Part 1 already said so.
- **Not caught: a targeted implant in my own data.** If something is already in the
  corpus, tailored, and dormant, no signature and no agent finds it. The compensating
  controls are Part 1's: outbound visibility, persistence alerting, and recovery
  nobody can delete.
- **Not caught: my own impatience.** The pipeline is bypassable by `cp`. Its real
  enemy is friction, which is why media auto-passes, why `quick` exists, and why the
  decision budget is an acceptance criterion.

## What we deliberately skip

| Tool | Why |
|---|---|
| Resident ClamAV daemon / on-access scanning | Part 1 settled this. A root-adjacent parser on every file read is net attack surface. One-shot, sandboxed, non-media only is the exception the skip table already allows. |
| `noexec` staging bind mount | Verified to force copy-instead-of-rename on promotion (`EXDEV`), which costs hours and a second copy of the batch, in exchange for stopping the one execution path that is not the threat. Mode bits do the job better. |
| Separate ingest uid | Only `nixos-rebuild` is NOPASSWD, so it adds a password prompt to every command, against a threat the accepted `user ≈ root` posture does not claim to stop. |
| A VM or disposable container for the whole corpus | The scanners are sandboxed individually, which is where the parser risk is. Staging hundreds of gigabytes inside a VM adds an I/O layer and a second copy for no additional containment. |
| Full-corpus AV | Throughput. Scanning 400 GB serially is a multi-day job to inspect photographs for Windows signatures. Bucket-aware scanning is the same protection in minutes. |

## Execution phases

Independent of Parts 1 and 2. I1 alone is most of the value, and the migration can
start on it.

- **I0, the exclude list and the staging directory. DONE 2026-08-16.**
  `/var/lib/airlock/ingest` exists via tmpfiles, 0700, operator-owned, outside `$HOME`
  (since the 2026-09-03 reinstall: `/var/lib/security-manager/ingest`; the old path is gone).
  The rsync exclude file was never needed: the source is a local drive, so the equivalent
  control is `my.security.airlock.ingest.skipPaths`, which scopes the scan and the
  gitleaks allowlist from one declaration.
- **I1, `ingest start` / `status` / `apply` / `verify`.** Stage, hash, inventory,
  bucket, promote, verify. No scanners, no agent. **Revised:** promotion is a copy, not
  a rename, and `start` should default to scanning a read-only mount in place rather than
  staging a second copy. `start` must still refuse what will not fit. The first run's
  inventory was done by hand (`find` + `file -N -f -` + awk); that shell pipeline is the
  specification for this phase.
- **I2, the scanners. DONE 2026-08-16.** `airlock-ingest-sandbox` and
  `airlock-ingest-signatures` ship in `security/airlock/ingest-scan.nix`, with clamav,
  yara, gitleaks, trufflehog, oletools, `file`, `b3sum` and convmv. Bucket-aware
  scheduling exists as shell, not as a tool. **Clustering does not exist** and is the
  main thing standing between this and a usable review surface.
  _Amended 2026-10-25: libarchive added, so `bsdtar -tvf` lists an archive inside the
  sandbox before anything is extracted._
- **I3, the agent pass.** Headless Claude over clusters, with the rule floor, the
  untrusted-data framing, and the `VERDICT:` first line. Degrades to `agent=skipped`
  without the CLI, exactly like `pull`.
- **I4, the Airlock page and `quick`.** The Ingest surface in the sidebar (the System
  Settings Security section, since 2026-08-29), `Docs.qml`
  copy for every term, and the one-off path that makes this a habit rather than a
  migration script.
- **I5, unscheduled.** Content-addressed dedup across batches; a retention policy for
  quarantined staging; wiring `quick` into the browser download directory as a watch.
  _Amended 2026-10-25: half of the watch exists. Brave downloads land in
  `/var/lib/security-manager/ingest/downloads` (`browsers/brave.nix`). Scanning and the copy
  out are still by hand with `security-manager-ingest-sandbox`; nothing watches the folder._

## Performance

Zero on the running system when idle: there is no daemon and no on-access hook.
During a batch the cost is real but bounded and deliberately backgrounded, `Nice=19`
and `IOSchedulingClass=idle` like the other Airlock units, so a scan does not fight
the desktop. Disk is the binding constraint, not CPU: promotion by rename means the
peak requirement is one copy of the corpus plus a margin, against 734 GB free today.

## Sources

- Part 1 (`2026-08-08_endpoint-security-plan.md`): the threat model, the skip table's
  ClamAV exception, the `user ≈ root` posture, and Layer 5's `ignore-scripts`.
- Part 2 (`2026-08-08_os-update-security-plan.md`): the door metaphor, the collectors →
  agent → human-gate architecture, the `VERDICT:` contract, the JSON-sidecar state
  decision, and the app conventions this plan extends.
- `rename(2)`: `EXDEV` across mount points, including bind mounts of the same
  filesystem. Verified experimentally on this machine 2026-08-11 (bind-mounted view to
  outside path: `EXDEV`; underlying path to the same destination: success).
- [ClamAV detection study, Splunk](https://www.splunk.com/en_us/blog/security/how-good-is-clamav-at-detecting-commodity-malware.html)
  and [ClamAV advisories](https://blog.clamav.net/): the 60% figure and the parser CVE record.
- [oletools](https://github.com/decalage2/oletools): `olevba` / `oleid` for macro detection.
- [gitleaks](https://github.com/gitleaks/gitleaks) (already in-repo as the pre-commit
  gate) and [trufflehog](https://github.com/trufflesecurity/trufflehog).
- [convmv](https://www.j3e.de/linux/convmv/man/): NFD to NFC filename normalization,
  the macOS-to-Linux transfer trap.
