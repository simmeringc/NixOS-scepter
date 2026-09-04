# 2026-08-16_app-sandboxing-plan.md: application confinement plan (part 4)

_Snapshot: 2026-08-16, amended 2026-08-17, 2026-08-23, 2026-08-29 and 2026-09-04. Status: **S4's
core LANDED and LIVE 2026-08-29** — the application door
(`modules/features/security/confinement/`, `my.apps.<name>`, nixpak engine + way-secure
security-context launcher) with Obsidian first through it, and S5 (Discord, Thunderbird)
DONE 2026-08-30 behind it; probes and the two engine
bugs found on the way are in `outputs/2026-08-29/SUMMARY.md`, and the plain-language
design with the engine trial criteria is `2026-08-28_sandboxing-posture-map.html`. The
skip of S0's remainder, S1, S2 and S3 to reach S4 first was an explicit decision, not
drift; they remain next. Earlier landings: one item of S0 (2026-08-17), the measurement
baseline `security-surface` LIVE 2026-08-23 (the suite is `security-manager`, the
renamed Airlock, live the same day)
(`2026-08-23_suite-state.md` carries that day's one-page picture). Part 4 of the security
plan (this one moved from `plans/` to `containment/` on 2026-08-29, gathering the
sandboxing record in one place; its sibling parts stay under `plans/`):
`2026-08-08_endpoint-security-plan.md` is Part 1 (posture),
`2026-08-08_os-update-security-plan.md` is Part 2 (the update lifecycle),
`2026-08-11_ingest-security-plan.md` is Part 3 (the data lifecycle). This is the runtime
lifecycle: what an application is allowed to touch once it is running. The living status
of this work is `2026-08-29_containment-status.md` beside this file; read that first._

_The occasion is Part 3's first real scan, which found 67 Obsidian community plugins,
131.5 MB of third-party JavaScript that executes on vault open with unrestricted access
to `$HOME` and the network. Parts 1 through 3 all assume that once code is running as
the user, it can do anything the user can. That assumption is now the largest remaining
hole in the posture._

_Amended 2026-08-17 to cover the clipboard: S0, the data-control finding, and the rows
added to the two tables below. The occasion for the amendment was an incident. Master
keys pasted during the backup work landed in `~/.cache/cliphist/db` in plaintext, and the
first restic run was 57 minutes from uploading that file to B2. The exclude landed in time
(`76e2a63`), so no snapshot holds it, and the credentials had to be treated as leaked
anyway. The clipboard belongs in this plan rather than the backup one, because "every
process running as the user can read it" is this document's subject and nothing else's._

## The gap, stated plainly

Every application on this machine runs with the full authority of the user account.
Obsidian can read `~/.ssh/id_ed25519`. Discord can read the KeePassXC database. A
`postinstall` script in a transitive npm dependency can read the sops age key and post it
anywhere. Nothing prevents any of this, and nothing would notice.

Part 1 accepted a `user ≈ root` posture on the grounds that this is a single-operator
box. That reasoning is sound for *privilege* and wrong for *applications*. Root access is
not what an attacker wants here; the interesting material is all readable without it.

What exists today, measured 2026-08-16:

| Control | Status |
|---|---|
| Active LSMs | `capability,landlock,yama,bpf,ima` |
| AppArmor | not active |
| SELinux | compiled into the kernel, not enabled |
| Flatpak | not installed |
| Per-app filesystem policy | **none** |
| Per-app network policy | OpenSnitch, in `log-only` (Part 1 Phase 3) |
| Per-app clipboard policy | **none**: niri offers `zwlr_data_control_manager_v1` and `ext_data_control_manager_v1` to every client |
| Clipboard history at rest | `~/.cache/cliphist/db`: plaintext, 68 MB, 750 entries, mode 0644 |
| systemd unit hardening | **29 units score UNSAFE, 3 EXPOSED, 16 OK, 2 SAFE** |
| Immutable system | yes: read-only `/nix/store` plus `storeVerify` |

Three useful facts hide in that table. **Landlock is already active**, which means
unprivileged per-process filesystem restriction is available today with no kernel
change and no new LSM to enable. **29 unhardened systemd units** is a free, purely
declarative win that needs no new mechanism at all. And niri already offers
**`wp_security_context_manager_v1`**, the per-client gate that the two data-control
globals are sitting behind, so the clipboard-read problem is a launcher away rather than
a compositor patch away.

## Are we actually worse than a Mac?

Worth answering directly, because the migration off macOS should not be a downgrade.

**Where macOS genuinely wins.** TCC is the big one: per-application consent for the
camera, the microphone, and the Documents, Desktop and Downloads folders, enforced by
the OS with a prompt the app cannot fake. There is no equivalent here, and it is the
single control this plan is trying to approximate. Gatekeeper and notarization also
give macOS a code-provenance story (who built this, has it been tampered with, has
Apple scanned it) that desktop Linux simply does not have.

**Where this machine wins, and it is not nothing.** The system volume is read-only *and*
cryptographically verifiable against its build inputs, which is stronger than SIP because
it covers every package rather than a list of protected paths. Every prior system state
is bootable, so a destructive change is a reboot away from undone. Updates go through a
review gate (Airlock) that macOS has no analogue for. And OpenSnitch is a per-application
outbound firewall, which macOS does not ship natively at all.

**Where the comparison is usually overstated.** macOS's App Sandbox is mandatory for App
Store apps and optional elsewhere. A Homebrew-installed CLI tool, a `pip install`, an
Electron app shipped outside the store: all run with the same unrestricted access to
`$HOME` that everything here does. The Obsidian plugin problem is *identical* on macOS.
So is the npm supply chain.

**Verdict:** this is a regression in one specific, real area (GUI applications reading
arbitrary user files) and an improvement in several others. It is not a downgrade
overall, and the regression is worth closing on its own merits rather than out of
comparison anxiety. The threat that actually matters here, third-party code running
inside a trusted application, was never covered on either platform.

## What actually threatens this machine

Ranked by likelihood of causing real harm, consistent with Part 1's finding that the
developer supply chain is the threat and commodity malware is not.

1. **Obsidian community plugins.** 67 installed, 131.5 MB of JavaScript, executing on
   vault open with full Node and network access. `obsidian42-brat` exists specifically to
   install plugins from arbitrary GitHub repos without community review;
   `templater` and `dataview` execute JavaScript embedded in note content, and the vault
   contains 26,873 notes. This is the highest-risk software on the system by a wide
   margin and it is not malware, it is a feature working as designed.
2. **Clipboard capture by anything with a Wayland connection.** Wayland's ordinary
   clipboard requires keyboard focus, which would make this a non-issue. The data-control
   protocols exist specifically to lift that requirement so clipboard managers can work,
   and niri hands them to every client. Any process that can reach `$WAYLAND_DISPLAY` can
   therefore mirror every copy, passively, forever, with no focus, no prompt and no log.
   That is every entry on this list, plus anything a shell can start. It needs no
   filesystem access at all, which is what makes it the cheapest attack here and the one
   least affected by the rest of the plan.
3. **npm, pip and cargo lifecycle scripts.** Part 1 Layer 5 set `ignore-scripts` for npm
   and pnpm, which covers install time. It does nothing about a dependency's runtime
   behavior once a project is running, and nothing about pip or cargo.
4. **Electron applications.** Discord and Thunderbird are Chromium plus Node. Their
   internal sandbox protects *them* from web content; nothing protects `$HOME` from
   *them*. _Amended 2026-09-04: both boxed 2026-08-30 (S5)._
5. **Browser extensions.** Same shape, better internal isolation, and the browser process
   still reads the whole home directory.
6. **Editor and language-server plugins.** Zed extensions, LSP servers, formatters: all
   run in-process or as child processes with full user authority. _Amended 2026-09-04:
   Zed is removed; the LSP-server and formatter shape remains._
7. **Unhardened system services.** 29 UNSAFE units. Lower likelihood than the above
   because most are not exposed to attacker input, but `cups` (9.2) and
   `NetworkManager-dispatcher` (9.6) both parse things they did not author.

Note what is *not* on this list: a virus in a downloaded file. Part 1 settled that and
Part 3's scan is confirming it.

## The crown jewels, and why they come first

Before confining applications, reduce what there is to steal. This is cheaper than
sandboxing, helps regardless of whether sandboxing ever ships, and is the only item here
that improves the posture on day one.

Currently readable by every process running as the user:

| Asset | Location | Consequence if read |
|---|---|---|
| SSH private keys | `~/.ssh/` | push access to every repo, access to every host |
| sops age key | `~/.config/sops/age/` | decrypts every secret in this repo |
| KeePassXC database + key | `~/` and Syncthing folder | everything |
| Browser session cookies | browser profiles | authenticated as the user everywhere |
| Cloud and API tokens | `~/.aws`, `~/.npmrc`, shell history | account access |
| Clipboard history | `~/.cache/cliphist/db` | the last 750 things copied, whatever they were |

An application that cannot reach these does not need to be trusted with them. Options,
in increasing order of friction: move them out of the default path and behind a
Landlock-restricted wrapper; hold them in a keyring unlocked per use; require a hardware
token for the SSH key so a stolen file is inert. The last is the only one that survives a
full compromise, and it is the one worth doing.

The clipboard is the odd row and the reason it is listed last. Every other asset can be
moved, locked, or put behind a hardware token, and then it stays put. The clipboard
refills itself. It holds whatever gets pasted next, so there is no version of this that
ends with the secrets taken out of it, and a password manager that clears the system
clipboard after ten seconds does not help, because the history already has a copy. Only
two controls work on a thing like that: bound how long it keeps what it takes, and bound
who can read it. It gets its own phase rather than a line in S2 because those are
different jobs from everything else in this table.

## Approach: four mechanisms, used where each fits

There is no single answer here, and picking one and forcing everything into it is how
these projects die.

**systemd unit hardening.** Purely declarative, no new dependency, immediate and
measurable via `systemd-analyze security`. Covers the 29 UNSAFE units and every future
service. `ProtectHome`, `ProtectSystem=strict`, `PrivateTmp`, `NoNewPrivileges`,
`RestrictAddressFamilies`, `SystemCallFilter`. This is the highest return per unit of
effort on the list and it should land first regardless of what else does.

**bubblewrap wrappers for GUI applications.** The tooling already exists in this repo:
`security/security-manager/ingest-scan.nix` ships `security-manager-ingest-sandbox` (with
`-signatures` and `-watchdog` beside it; the `airlock-*` names until 2026-08-23), and Part 3 proved it
works, including the three traps (PATH does not survive, `/etc` symlinks do not resolve,
memory caps must be cgroups not rlimits). The hard part for GUI apps is not the sandbox,
it is Wayland, D-Bus, PipeWire and portals: an app in a bubble that cannot open a file
dialog is an app that gets unwrapped within a week. Note also what a bubble does not do on
its own. Bind the Wayland socket into it, as every working GUI wrapper must, and the app
is an ordinary unrestricted Wayland client that can still read every clipboard change and
still screencopy the display. Filesystem confinement and Wayland confinement are separate
jobs needing separate mechanisms, and a wrapper that does only the first will read as
finished while leaving the clipboard wide open.

**Landlock.** Already active, at ABI 7 as measured 2026-08-23 (filesystem, network,
ioctl, signals). Unprivileged, per-process, no policy files, no daemon, and its
restrictions are inherited by every child and cannot be dropped. The natural fit for
wrapping a *specific* command (a build, an `npm run`, a plugin host) rather than a whole
desktop application. Worth prototyping precisely because it needs no system-wide change.

**Correction, 2026-08-23: Landlock cannot express a machine-wide floor.** A session-wide
baseline that denies the crown jewels to everything spawned under it was proposed on the
strength of that inheritance, and it does not work, because Landlock is ALLOWLIST-ONLY:
a ruleset grants access to path hierarchies and there is no deny rule. "Deny the age key,
allow everything else" therefore requires enumerating and granting every other path, after
which any directory an application creates later is denied because no rule covers it. That
fails in exactly the confusing way this plan warns gets security systems switched off.

The salvageable form applies the ruleset PER SHELL rather than once per session, so the
enumeration is rebuilt at every launch and never goes stale; that still covers the
"downloaded a binary and ran it in a terminal" case, which is the one an application door
misses. It is a different and larger design than a session floor, and it is not scheduled
here yet. What this changes about the plan: there is no cheap universal floor, so
per-application confinement (S4/S5) is the mechanism that actually scales, and the
crown-jewels work (S2) carries more weight than it did, because a hardware token makes a
stolen key inert without needing any confinement at all.

**Wayland security contexts.** The other half of the bubblewrap story, and the answer to
threat 2. niri gates its privileged protocols on one per-client predicate,
`client_is_unrestricted`, which reads `ClientState.restricted`; that flag is set true for
any client connecting through a security-context socket (`src/niri.rs:2254`, `2311-2324`;
`src/handlers/mod.rs:505-508`). Both data-control globals sit behind it, and so do
screencopy, virtual keyboard, virtual pointer, input method, foreign-toplevel and output
management. So for a wrapped application the clipboard fix is a property of the socket it
is handed, not a patch to the compositor, and it arrives with screen capture and synthetic
input closed off in the same move. The missing piece is the launcher: nothing in nixpkgs
creates a security-context socket standalone, Flatpak is the only shipped consumer, and
the client side is a small program (`create_listener`, `set_sandbox_engine`, commit, then
hand the socket into the namespace as `WAYLAND_DISPLAY`). Write it once and every wrapper
after it is strictly better.

**Flatpak, for specific applications only.** Buys a maintained sandbox profile and
working portals for free, which is exactly the expensive part of the bubblewrap path, and
it is the one packaged thing that already sets up a security-context socket rather than
leaving that to be written. Costs a duplicate runtime and moves those apps outside the
nixpkgs closure, which fights this repo's whole premise. Justified for one or two applications where the portal work
would otherwise be prohibitive, never as the default.

## The baseline, and the thing that measures it

**Landed 2026-08-23: `security-surface`**, in
`modules/features/security/security-manager/`. A read-only report of what is exposed right
now: which kernel controls are actually on, which high-value files any process running as
this user can still open, what fraction of the launchable application set is confined, and
who can currently read the keyboard and the screen. It emits the same data as JSON so the
app renders it rather than re-deriving it, because two implementations of a security
number is two numbers that disagree.

It measures rather than enforces, deliberately and first. Coverage is 0% today, and that
number only means anything if it is taken the same way before and after each stage below.
The reading on the day it landed, which is what every later stage moves:

| | |
|---|---|
| Landlock ABI | 7 |
| ptrace_scope | 1 (a process may read only its own children's memory) |
| /nix/store | read-only |
| High-value files exposed | 6 of 6 |
| Launchable applications | 115 |
| Confined | 0 (coverage 0%) |
| Keyboard readers | niri, xremap, voxtype, its PTT watcher |

The directory it lives in is the home of the whole suite: Airlock was renamed
`security-manager` on 2026-08-23, joining the manager family, and the confinement work
was born under the final name. The 93-file move was deferred for a few hours while a
parallel session held 85 files dirty in the working tree, then landed the same day once
the tree quieted; the `airlock` CLI name survives as a silent alias, and the dated
records keep the old name as history.

## Execution phases

Each phase is independently useful. S0 and S1 both measurably improve the posture and
need nothing new.

- **S0, the clipboard. Item 1 landed 2026-08-17.** Four items, in the order they pay off.
  1. **Keep it off the wire. DONE (`76e2a63`).** `~/.cache/cliphist` is the sole entry in
     the restic exclude list, and it is the entry that set the rule for that list: a path
     is excluded only when the data must not leave this machine, never for size. The hdd1
     archive takes the vault path only, so nothing else was uploading it.
  2. **Bound retention by time, not by count.** cliphist's whole option set is
     `-max-items`, `-min-store-length`, `-max-dedupe-search`, `-preview-width` and two
     paths. None of them is a clock. The store sits at exactly the 750-item default today,
     so the real retention is "however long it takes to copy 750 things", which is about a
     month at this rate and would be a year on a quiet one. That is not a policy, it is an
     accident of usage. Wipe on a timer, on session end, or both.
  3. **Honor the sensitive hint.** `wl-paste --watch` sets `CLIPBOARD_STATE=sensitive` in
     the spawned command's environment when the copying application offers the
     `x-kde-passwordManagerHint` MIME type. cliphist ignores the variable; nothing in the
     binary references it. A wrapper between the watcher and `cliphist store` that exits on
     that value is three lines. Be honest about its reach: KeePassXC sets the hint, a
     browser extension copying out of Bitwarden does not, and a key pasted out of a
     terminal never will. It covers the tidy case, not the case that actually happened.
     The integration is the awkward part, not the wrapper. Noctalia starts the watchers
     itself (`autoWatch`), which is why `niri-clipboard.nix` ships no watcher unit today,
     so this means either turning that off and owning the units or shadowing `cliphist` on
     `PATH`. Own the units; the shadow is a trick that outlives whoever understood it.
  4. **Fix the mode.** The db is 0644 inside a 0700 directory, so the directory is doing
     all of the work. Make the file 0600 as well, so a widened parent or a future bind
     mount cannot publish it quietly.

  Acceptance: the db is 0600, nothing in it predates the retention window, and a string
  copied with `wl-copy --sensitive` never appears in `cliphist list`. What S0 explicitly
  does not do is restrict who can read the live clipboard. That is S4 and S5's job, and
  until they land the honest summary is that S0 bounds how long a secret sits on disk and
  does nothing about who watches it go past.
- **S1, systemd hardening sweep.** Take the 29 UNSAFE units, hardening the ones this
  repo owns first (immich, restic, backrest, opensnitch, the airlock timers), then the
  upstream ones via `systemd.services.<name>.serviceConfig` overrides. _Amended
  2026-09-04: of that list, backrest never had a module, restic is off by decision, and
  the timer is `security-manager-pull`, unarmed; the measured unit list is F1 in
  `../plans/2026-08-30_security-register.md`._ Acceptance
  criterion: no unit this repo declares scores above 5.0, and the count of UNSAFE units
  is recorded here before and after. Free, reversible, no runtime risk beyond a service
  failing loudly at restart.
- **S2, crown jewels.** Move the SSH key to a hardware token. Confirm the sops age key
  and KeePassXC database are not readable by an arbitrary user process, or accept and
  document why not. This is the phase that helps even if every later phase is abandoned.
- **S3, Landlock prototype on one command.** Wrap `npm`/`pnpm` so a project's scripts see
  the project directory and nothing else. Small, self-contained, and it targets threat 3
  directly. Proves the mechanism before committing to it.
- **S4, Obsidian.** The highest-risk application gets a bubblewrap wrapper: the vault,
  the config directory, and nothing else in `$HOME`. Expect the Wayland/portal work to
  dominate, and note that it is the same work that buys the clipboard restriction: the
  wrapper has to hand Obsidian a Wayland socket regardless, so making that a
  security-context socket costs the launcher and nothing else, and takes data-control,
  screencopy and virtual input away from 67 plugins in one move. Write the launcher here.
  Prerequisite already identified in Part 3: do not import
  `.obsidian/plugins/` from the corpus, reinstall from the community store instead, and
  reconsider whether 67 plugins are all load-bearing.
- **S5, the remaining Electron apps. DONE 2026-08-30.** Discord and Thunderbird, same
  pattern as S4, by which point the portal work is done once and reusable; both boxed
  2026-08-30 (`2026-08-29_containment-status.md`).
- **S6, unscheduled.** AppArmor if the per-app policies turn out to want something
  Landlock cannot express. Browser profile isolation. Flatpak for anything where the
  wrapper cost stays prohibitive.

## What we deliberately skip

| Approach | Why |
|---|---|
| SELinux | Compiled in but not enabled, and enabling it means a policy for the whole system on a distribution that does not ship one. Enormous effort, and Landlock plus systemd covers the realistic threats. |
| Sandboxing everything | A wrapper that breaks file dialogs gets removed. Confine the applications that run third-party code; leave `vlc` alone. |
| A VM per application | Part 3 settled the equivalent question: the cost is real, the containment gain over namespaces is small, and the friction guarantees abandonment. |
| Turning off data-control system-wide | It is the protocol the clipboard manager itself runs on, so removing it removes the feature and leaves the risk: a user who copies passwords anyway, now with no history in which to notice it. Restrict it per client, do not delete it per system. |
| Encrypting the clipboard database | It would be decrypted by the session for the session's entire life, which is precisely when every process that wants it is running. Bounded retention is the control. Encryption at rest here is theatre. |
| Waiting for a complete design | S1 is free and independent. Shipping it before the rest is settled is strictly better than shipping nothing. |

## What this catches, and what it cannot

- **Caught: a plugin or dependency reading credentials it has no business reading.** The
  central case, and the reason for the plan.
- **Caught: blast radius of a compromised service.** S1 turns "runs as root with full
  filesystem access" into "runs with a private tmp and no home directory".
- **Caught after S0: a secret outliving its own rotation on disk.** A password pasted once
  currently sits in the history until 750 more copies push it out, and sat one restic run
  away from a 90-day retention window until 2026-08-17. Bounded retention closes both.
- **Caught after S4 and S5: a wrapped application reading the clipboard.** A
  security-context socket takes data-control, screencopy and synthetic input away from the
  applications that run third-party code, which is where they are actually dangerous.
- **Not caught: an unwrapped application reading the clipboard.** Everything outside a
  security context keeps data-control, and that is most of the system for as long as S4 and
  S5 are unstarted. Worse, the clipboard is read-only-passive: there is no log, so an app
  doing this leaves nothing behind to find afterwards.
- **Not caught: the paste itself.** Confinement bounds where a secret goes after it is
  copied. It has nothing to say about pasting a master key into a window in the first
  place, which is what happened here. That one is a habit, not a control.
- **Partly caught: exfiltration.** OpenSnitch sees the connection, but it is in
  `log-only`. Confinement and Part 1's Phase 3 tightening are complementary and neither
  substitutes for the other.
- **Not caught: an application abusing what it legitimately needs.** An Obsidian plugin
  confined to the vault can still read every note in the vault. Confinement bounds the
  damage; it does not make third-party code trustworthy.
- **Not caught: kernel escapes.** Namespaces and Landlock share one kernel. Accepted, and
  consistent with Part 3's reasoning about the ingest sandbox.

## Sources

- Part 1 (`2026-08-08_endpoint-security-plan.md`): the `user ≈ root` posture this plan
  revisits, Layer 5's `ignore-scripts`, and OpenSnitch's `log-only` state.
- Part 3 (`2026-08-11_ingest-security-plan.md`): the Obsidian plugin finding, and the
  working bubblewrap sandbox (plus its three implementation traps) that S4 builds on.
- `systemd-analyze security`: the 29 UNSAFE baseline, measured 2026-08-16. Re-measure at
  the end of S1 and record both numbers here.
- [Landlock](https://landlock.io/): unprivileged per-process filesystem restriction,
  active in this kernel's LSM list today.
- [bubblewrap](https://github.com/containers/bubblewrap): the mechanism already in this
  repo, and what Flatpak uses underneath.
- [systemd.exec(5)](https://www.freedesktop.org/software/systemd/man/systemd.exec.html):
  the `Protect*` / `Restrict*` directives S1 applies.
- Live Wayland registry under niri 26.04, measured 2026-08-17: `zwlr_data_control_manager_v1`
  v2, `ext_data_control_manager_v1` v1, `wp_security_context_manager_v1` v1, all advertised
  to an ordinary unprivileged client.
- niri 26.04 source: `src/niri.rs:2254` defines `client_is_unrestricted`, `2311-2324` puts
  both data-control globals and the security-context manager behind it, and
  `src/handlers/mod.rs:505-508` is where a security-context client is marked `restricted`.
- `wl-clipboard(1)`, version 2.3.0: the `CLIPBOARD_STATE` protocol, and the detail that
  `sensitive` is set only when `x-kde-passwordManagerHint` appears among the offered MIME
  types, which is what bounds how far S0 item 3 reaches.
- `cliphist -h`: the complete option set, measured 2026-08-17 along with the store itself
  (68 MB, 750 entries at the 750 default, 52 of them images, mode 0644 in a 0700 directory).
- `modules/features/services/restic.nix` and commit `76e2a63`: the exclude that landed, and
  the rule it established for that list.
- `modules/features/desktop/niri/niri-clipboard.nix`: the stack S0 has to work with, and
  the `autoWatch` behavior that decides how item 3 gets wired in.
