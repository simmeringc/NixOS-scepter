# NixOS Manager

**Status: built 2026-08-17.** The CLI and the window exist and run. Unproven over time: no
generation has been rolled back through it and no prune has been run through it yet.

_Naming, 2026-09-04: "Airlock" throughout is the security suite, renamed `security-manager`
on 2026-08-23; `airlock` survives as an exec alias, so the verbs quoted here still run._

_2026-09-04: the counts below (333 generations, numbered to 347) are the 2026-08-17
measurement. The 2026-09-03 root reinstall reset the history: 15 generations live, and
`/var/lib/nixos-manager/subjects.tsv` was carried back by hand._

The second homegrown application. Airlock owns whether the system should change. This one owns
what the system currently *is*, and how to move between the states it has already been in.

## 1. The problem

There are 333 system generations on this machine and no way to look at them.

That is not an exaggeration of an inconvenience, it is the literal state. Before this:

- The **boot menu** listed every one of them in a 4K text console rendered with an 8x16 bitmap font.
  Unreadable and unusable, and it is the emergency path anyway. Fixed separately in
  `base/boot.nix` (`consoleMode = "1"`, `configurationLimit = 40`; the first attempt used
  `consoleMode = "0"`, which overshot into enormous soft glyphs on 25 rows).
- **`nvd` and `nix-diff` were installed but unreachable.** Both are vendored into Airlock's
  `runtimeInputs` and into the devShell, so they exist in the store and resolve inside those
  contexts, and neither is on an interactive PATH. They looked installed and were not.
- **Generations were never pruned**, by deliberate policy (`base/nix.nix`: `nix.gc.options =
  ""`, no `--delete-old`, ever). The policy is right. The reason they accumulated is that the
  deliberate manual act it asks for is annoying enough that nobody performs it.
- **`nixos-rebuild list-generations` needs root** for a read-only question, because it wants
  a lock on the system profile.

`nh` (added 2026-08-17 in `base/nh.nix`) covers the terminal half. This covers the half a
terminal is bad at: hundreds of rows, cross-referenced against git, diffed pairwise, pruned
with a preview.

## 2. The Airlock boundary

Airlock already reads generations. `airlock generations --json` exists in `suite.sh`, and
`UpdatesPage.qml` renders the last 8 under "System generations (nix profiles)".

**That stays.** It is not duplication, because it answers a different question:

| | Airlock | NixOS Manager |
| --- | --- | --- |
| Question | "I applied an update. How do I undo it?" | "What is my system made of, and where has it been?" |
| Scope | Last 8, read-only, in update context | All 333, diffable, prunable, actionable |
| Lives on | UpdatesPage, below the apply gate | Its own application (since 2026-08-29 a section of the one System Settings window; `nixos-manager gui` lands on it) |

The rule: **Airlock owns change that has not happened yet. NixOS Manager owns state that
already exists.** An update candidate is Airlock's. A generation is a fact about the past
and belongs here.

The two do not share code and do not call each other. NixOS Manager has its own collector
reading the same profile symlinks, which is nine lines of shell, and that is cheaper than
the coupling.

## 3. Surfaces

Five pages. Every one of them started as a CLI subcommand emitting JSON, per the style guide
(`subsystems/app-design/quickshell/2026-08-17_style-guide.md` §1).

### Overview

Four tiles rolling up the others, plus the two facts that do not belong to any single page:
current generation and total store size. Click a tile to go to its page.

### Generations

The reason the application exists. All 333, newest first (numbered to 347: the gaps are earlier collections):

- number, with markers for **current** (the profile default, so what boots next) and
  **booted** (what is running right now, read from `/run/booted-system`). These disagree
  after any switch you have not rebooted into, and that disagreement is worth seeing.
- build date and the label `base/generations.nix` writes
- kernel version
- **the commit subject**, resolved from `system.configurationRevision`, with dirty builds
  flagged as such because a dirty tree is not reproducible from its commit

That last one is the payoff. `generations.nix` already records the full git rev of every
build. Nothing has ever read it back. Joining it against `git log` turns a list of opaque
timestamps into a list that says `fix(boot): make the generation menu readable`.

Actions per row: **diff against current** (opens nvd output in a modal), **roll back to
this**, **set as next boot**. The last two open a terminal, because both need root and both
should ask again.

Rows whose store path no longer exists are marked, not hidden. None are in that state today
(all 333 links resolve), and the field exists because after the first prune some will be,
and a generation you cannot boot is exactly the thing you want labeled rather than silently
dropped.

### Store

Where the disk went, and the one button that gets it back.

- store size, `/boot` usage, generation count
- closure size per generation, on the slow tier (§4)
- **a named list of the generations a prune would remove**, with a confirm that runs it

That preview is the point. The never-prune policy in `nix.nix` says pruning is a deliberate
manual act. Making the deliberate act one button with a visible consequence is what turns
the policy from true-on-paper into true-in-practice. The defaults are `--keep 20
--keep-since 30d`, which is conservative enough that the button is not a trap.

**The preview is computed here, not shelled out to `nh clean --dry`.** nh needs root even to
preview, and a preview that opens a password prompt is not a preview. So the keep policy is
replicated in `gc_preview`: survive if you are among the newest N, *or* newer than the
cutoff, *or* current, *or* booted. Everything else is listed by number, date and commit
subject. `nh` still owns the actual deletion, because it handles the system profile, the
Home Manager profile and the user profiles in one pass and hand-rolled `nix-env` calls do
not. The duplication is the price of a preview that does not ask for a password, and it is
worth it. If nh ever changes its keep semantics, this is the thing that goes stale.

Also a launcher for **`nix-tree`**, which answers "why is my closure 42GB" better than
anything worth reimplementing. It opens in a terminal. Do not rebuild it in QML.

### Flake

Every locked input, each with its pinned rev, its `lastModified`, and days since. Six at
the root today, seven nodes once `nixpkgs-lib` is counted. Read-only.

**Updating is Airlock's.** When something here is stale, the page says so and says where to
go. It does not grow a button, because a lock bump that skips the candidate branch, the CVE
scan and the quarantine clock defeats the entire update security model.

### Search

Three questions a NixOS user asks constantly and currently answers in a browser:

- **package / option search** via `nh search`
- **which package provides this file** via `nix-locate`. New capability: `nix-index` was not
  installed. It needs a weekly timer to build the index, which is the only reason it is not
  free.
- **why is this in my system** via `nix why-depends` against the current system closure

## 4. Cost budget

Measured on this machine, 2026-08-17, 333 generations:

| Collector | Cost | Tier |
| --- | --- | --- |
| generation list from profile symlinks | < 100 ms | fast |
| `git log --format='%H%x09%s'`, 660 commits | 7 ms | fast, one call |
| `nix path-info -S` for all 333, batched | **3.1 s** | on demand |
| `nix path-info -S` for one | 92 ms | fast |

So the generations collector has two modes. `generations --json` is the cheap one and
renders instantly. `generations --json --sizes` adds closure sizes and is fired once after
the list is on screen, merging when it lands.

The commit subjects are the interesting case. The naive shape is `git log -1 --format=%s
<rev>` per generation, which is 333 git invocations. One `git log --format='%H%x09%s' --all`
into a map and a join costs 7 ms total. This is the same lesson `suite.sh` learned the
expensive way: **every process is an execve record in the flight recorder**, so batch or do
not spawn.

Nothing here polls hard. Generations change once per switch, the store changes on GC, and
flake inputs change weekly. The full refresh is 60s and there is no fast tier, because there
is no fact on any of these pages that can change without the user having caused it.

## 5. Deliberately not built

- **Update actions.** Airlock's, permanently. See §2.
- **A reimplementation of `nix-tree`, `btop`, `gdu` or `filelight`.** All are already
  installed and all are better than a QML approximation. Launch them.
- **`nixpkgs-review`.** For nixpkgs PR reviewers. Not this machine's job.
- **`nix-du`.** Answers the same question as `nix-tree`, worse, and drags in graphviz.
- **`manix`.** Its docs database lags and `nh search` covers options.
- **`dix`.** A faster `nvd` rewrite. Not worth the churn when Airlock already depends on
  `nvd` and this application now does too.
- **Automatic pruning.** `nix.gc.options` stays empty. This application makes the manual act
  easy; it does not make it automatic. The policy is not being reversed by a GUI.
- **A bar widget.** Airlock has one because a security posture has an ambient state worth
  glancing at. Generation count does not. Nothing here is urgent. _2026-09-04: moot since
  2026-08-29; the five applications share one System Settings window and one bar gear._

## 6. Open questions

- **The boot marker is an inference.** Reading which entry systemd-boot will actually pick
  means reading `/boot/loader/loader.conf`, and the ESP is root-only. What it shows
  instead is the `system` profile symlink, which is what the last `switch` or `boot` set and
  is therefore right in every case except someone editing the ESP by hand. Pairing it with
  `booted` from `/run/booted-system` covers the case that actually bites, which is having
  switched and not rebooted. Good enough; revisit only if the ESP is ever edited directly.
- **`nix-index` cost.** The weekly index build is not measured yet. If it is expensive it
  should move to the same idle scheduling as the store-verify timer.
- **What to do at 1000 generations.** The list is virtualized so rendering is fine, but the
  honest answer is that a prune should have happened long before then. Watch whether the
  Store page's button actually gets pressed. If it does not, the policy conversation
  reopens with evidence.
