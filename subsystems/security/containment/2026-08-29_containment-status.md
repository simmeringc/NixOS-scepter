# 2026-08-29_containment-status.md: where app containment stands

_Living document, first written 2026-08-29. **This is the one to read first and the one we
keep updating.** It carries the current state of application containment on this machine:
what is confined, what is not, what is next, and the open risks. The dated design and the
run evidence live in the files indexed at the bottom; this file is the running summary that
points at them. Update it in place as the work moves; the update log at the end records
each change so the history stays legible without git archaeology._

## At a glance (as of 2026-08-31)

| | |
|---|---|
| Confined apps | **3** — Obsidian, Discord, Thunderbird |
| Launchable apps | **59** (from 114 desktop entries; the counter was corrected 2026-08-31) |
| Coverage | 3/59, **5%** |
| Engine | nixpak (pinned input), on trial, our `my.apps` interface owns the seam |
| Wayland gate | way-secure security-context socket per app, verified stripping the privileged protocols |
| High-value files still exposed to unconfined apps | 6 of 6 (unchanged: the door bounds confined apps, it does not lock the files themselves) |

The headline: the machinery works and three real apps run inside it, verified from inside
the box. Coverage is low because only three apps are through the door. The number that
matters is not the percentage yet, it is that the door exists and is proven.

## The standardized model (the rule everything follows)

Settled 2026-08-29, correcting an earlier and weaker framing ("confine the apps that run
third-party code"). That was a friction heuristic, not a principle, and on a system where
essentially all software is third-party it draws the line in the wrong place.

**Rule 1 — contain everything outside a minimal, enumerated trusted base.** The only
things that may run unconfined are the components that *implement* containment, because a
box cannot contain the thing providing it: the kernel, systemd PID 1, niri, the session
manager, the sandbox tools (bubblewrap, pasta, xdg-dbus-proxy, way-secure), and the
security tooling that observes them. That list is short, written down, and driven toward
zero. Everything else is contained, and an exception is a declaration in the repo with a
stated reason, never a default.

**Rule 2 — containment must be fully observable; it may never blind the log pipeline.**
Anything we put in a box emits, attributed to that app, on every boundary it has: denied
message-bus calls, its network activity, and file access to the crown jewels. This is a
property of the door itself, inherited by every app, not per-app wiring. The rule exists
because of a real regression: the pasta fix that closed the X11 leak also took per-app
network attribution away from OpenSnitch. Prevention and detection are both required, and
a fix that trades one for the other is incomplete.

**Rule 3 — one model, three mechanisms, because the process types differ.** A GUI app, a
background service and a terminal command cannot be confined by the same tool. GUI apps
use the `my.apps` door (bubblewrap + security context + filtered bus). System services use
systemd hardening (which also brings seccomp and cgroups). CLI and dev commands use
Landlock. Same rule, same observability spine, three enforcement paths.

**Why pasta is in the model, since it looks like an odd import.** Closing the X11
back-channel *requires* the app to have its own network namespace; an isolated namespace
has no connectivity by itself, and pasta is what puts connectivity back. It is not an
optional dependency to reconsider: remove it and the choice is a leaking box or an app
with no internet. What it cost was attribution, and that was repaid the same day by an
eBPF connect-time probe rather than by dropping pasta: the probe sees both the app's own
socket inside the box and pasta's onward connection, so a boxed app's traffic is traceable
end to end (`../logging/2026-08-29_logging-status.md`).

**Tooling, settled.** Namespaces: in use, they are the box. seccomp: a real gap for GUI
apps (the engine does not support it today) and free for services via systemd hardening.
Landlock: the mechanism for the command-line half, not yet started. cgroups: already
isolated per box; resource caps are a reliability nice-to-have, not a wall. Firejail:
never — it needs root to do what bubblewrap does without it, and has the escape history to
match.

## What is live

- **The application door**: `my.apps.<name>` in `modules/features/security/confinement/`.
  Declaring an app there installs it confined by default: a private filesystem view (only
  its granted folders exist), a deny-by-default session bus, portals for file dialogs, a
  per-app security-context Wayland socket, network routed through an isolated lane, and no
  microphone, camera or GPU unless granted.
- **Obsidian, wrapped**: sees only its vaults folder and its own settings; its 57 community
  plugins run inside that box. Verified from inside: SSH keys, secrets, passwords and
  browser profiles are absent (not merely denied), background clipboard recording is
  refused, the old X11 back channel is refused, and normal use (file dialogs, GPU, network)
  works.
- **The registry feeds the report on its own**: every declared app shows up in
  `security-surface`, so the coverage number moves as apps are added, with no second list.
  Since 2026-08-31 the *denominator* is derived too: apps, not desktop entries, by three
  spec-driven rules (NoDisplay/Hidden, no-Exec, same store path = one app), so a newly
  installed app counts correctly with no list to edit.
- **Every box is re-verified, automatically** (2026-09-02): a build-time check on the
  launch chain that fails the rebuild, and `confinement-verify` at every login and
  switch, reported as `confirmed N/M` in `security-surface`. Details under "What is
  next", item 7.
- **Nothing loads into a box through the environment** (2026-08-31): the launcher strips
  `DISPLAY`, `LD_PRELOAD` and `LD_AUDIT`. There is exactly one environment channel into a
  box, the user manager's environment block, and any process running as this user may write
  it with `systemctl --user set-environment`. The calling shell's environment never arrives
  at all — measured, not assumed.
- **Local time and the system trust store** are baseline in every box: the host's
  `/etc/localtime` (so timestamps are not UTC) and the cacert bundle plus `SSL_CERT_FILE`
  (so apps that read the system store verify TLS correctly; Electron ships its own).
- **Discord, wrapped**: its own config only, gpu, private x11, audio, camera, keyring
  (`org.freedesktop.secrets` — the one dangerous grant on the roster; the playbook's
  tier model governs who else ever gets it). Verified: logged in, own netns, jewels
  absent, second launch reuses the instance.
- **The facts baseline**: every box unconditionally carries identity
  (passwd/group/nsswitch), machine-id, os-release, local time, the CA bundle, fonts,
  locale, CPU topology, coreutils on PATH, and a stable per-app /tmp. No toggle, by
  design: absence of any of these produced real, misleading crashes.
- **Everything a box emits is collected** (Rule 2, met for three of the four boundaries):
  the filter proxy runs with `--log` so every bus call and every withheld name leaves a
  record; the app launches as a systemd user service so that record and the app's own
  output both land in the journal, tagged `confined-<name>`; and its network activity is
  recorded and attributed to the box by the connect probe. What is still not observed is
  filesystem reaching *within* a box: an app asking for a path that is not in its world
  gets "no such file", and there is no denial to log because there is no rule to deny.

## What is next, in order

Reordered 2026-08-29 under Rule 2: **observability before coverage.** Wrapping more apps
on a foundation that cannot report is how a blind spot gets multiplied.

The full-coverage plan beside this file carries the same order as numbered steps. Steps 0
(strip the loader variables) and 1 (fix the coverage counter) are **done, 2026-08-31**;
**the next concrete boxing work is its step 2, Wave 1: Bitwarden and KeePassXC.** They hold
every other secret on the machine, and the plan's standing caution applies — neither should
need `org.freedesktop.secrets`, and if either does, that is a finding worth stopping on.

1. **Finish observability on the door**, so every later app inherits it:
   - **Durable collection of the bus log: DONE 2026-08-29.** Every confined app now
     launches as a transient systemd user service with a stable SyslogIdentifier, so its
     output is journald's by default and `journalctl --user -t confined-<name>` is that
     app's log across launches. Verified live: both streams from inside the box land in
     the journal, the filtered bus calls and the app's own messages. It is archived by
     the existing nightly job with no new wiring, being ordinary journal content, and the
     app's cgroup is now a unit of its own so a pid in an audit record maps back to the
     box that owns it.
   - **Per-app network attribution: DONE 2026-08-29.** What pasta took from OpenSnitch is
     restored, and by a better mechanism than the per-app pasta capture proposed here: an
     eBPF connect-time probe records every connection with its program, destination and
     confined-app tag, host and box alike. Proven against traffic generated inside
     Obsidian's sandbox — both the app's own socket (tagged `app=obsidian`) and pasta's
     matching onward connection were recorded, so a boxed app's traffic is traceable end
     to end. See `../logging/2026-08-29_logging-status.md`.
   - **Crown-jewel tripwires**: an audit watch on the SSH key, age key and password
     database, so *any* process touching them fires, independent of which box it came
     from. High signal, and it covers unconfined processes too.
2. **Hands-on acceptance of Obsidian** (needs the user, not code): open and save files
   through the dialog, and a week of daily use. A box that gets in the way is a box that
   gets removed, so this week decides whether the policy is right.
3. **seccomp for the GUI boxes**: the engine does not support it today, so this is either
   an upstream contribution, a wrapper of our own around the launcher, or an accepted gap
   recorded with its reason. Services get it free via systemd hardening.
4. **Extend the door across the rest of the GUI set** (trusted base excepted): Discord,
   Thunderbird, the editor, then the remainder. Browsers are a deliberate special case —
   wrapping one naively can break its own internal sandbox, so it needs its own pattern
   researched first, not the standard treatment.
5. **The other two mechanisms** (Rule 3): the systemd hardening sweep for services, and
   Landlock for CLI and dev commands, both on the same observability spine.
6. **The deferred earlier phases**: the Obsidian plugin triage and moving the SSH key to a
   hardware token. These are in the Part 4 plan beside this file as S0–S3.
7. **A regression test: DONE 2026-09-02.** Two layers in `confinement/`. At build time,
   the assembled user profile is checked for every declared app (both launch names are
   the journaled launcher, its target is a nixpak wrapper, it strips the three
   environment names, the confined desktop entry exists and starts the app, no desktop
   entry anywhere runs the wrapper around the launcher); a failure fails the rebuild.
   Exercised against all four historical bugs, each one caught. On the machine,
   `confinement-verify` (a user unit at login and after every switch, also a command)
   starts each real box around `confinement-probe` and judges what it sees inside:
   jewels absent, no host sockets in the runtime dir, no capabilities, NoNewPrivs,
   own process table, host X0 unreachable, clipboard watch refused, outbound working.
   `security-surface` now prints `confirmed 3/3` beside `confined 3`, from that verdict
   file, and says "never this session" rather than passing when the file is absent.

## What boxing a second app taught us (Discord, landed 2026-08-30)

Discord is IN and stable — logged in via the keyring grant, isolated netns, ssh and the
vault absent from its world, single-instance behavior working. Landing it took two
sessions and EIGHT door fixes that Obsidian alone never exposed; the full fault list,
the three-tier grant model it produced, and the debugging recipe now live in
`2026-08-30_app-compatibility-playbook.md` beside this file — read that before boxing
the next app. The first session's three faults, kept here for continuity:

**The door was launching the wrong binary, and the report was lying about it.** It ran
`${wrapped}/bin/<name>`, but nixpak wraps the package's *mainProgram*. discord ships
`bin/Discord` (wrapped) beside `bin/discord` (the original, raw), so the app ran with no
box at all — while the confined registry counted it as protected. A security report
claiming coverage it does not have is worse than no report. Now `lib.getExe`, which
resolves to the binary nixpak actually wrapped, so the two cannot drift. Any package
whose mainProgram differs from its attribute name would have hit this.

**Boxes had no PATH.** An app whose own launcher shells out to ordinary tools died on
`ln: command not found` before drawing a window. The trap was already on record from the
ingest sandbox and had simply not been applied here.

**Boxes lacked CPU topology.** Chromium reads `/sys/devices/system/cpu` at startup and
segfaults without it. Read-only and not sensitive; withholding it broke every
Chromium-based app for no gain.

**The second session peeled five more layers** (each minidump- or probe-proven, all
engine-level so every box inherits them): DISPLAY must be absent-not-blank; an `x11`
dial giving a box-PRIVATE xwayland-satellite for native code that demands X
unconditionally; that satellite needs Xwayland on PATH and is never silenced; a facts
baseline (passwd/group/nsswitch + machine-id/os-release, matched against Flatpak's
decade-tested runtime as the answer key) because even a private X server refuses clients
it cannot identify; and a stable per-app /tmp, because Electron's single-instance
markers live there and a per-launch tmpfs made every keypress boot a duplicate app (9
Obsidians, 3 Discords, live). Details and the tier model: the playbook.

**The transferable lesson:** the first app through a door proves the door exists; the
second proves it generalises. Everything above was invisible with a sample size of one,
and two of the three would have silently weakened every app added later.

## Open risks and honest limits

- **Containment is still more wall than tripwire, but less so.** A boxed app reaching for
  a file it cannot see gets "no such file" and nothing is recorded: there is no path to
  deny and no denial to log, because the path simply is not in the box. That part stands.
  What has changed: bus calls now log, and network activity is fully recorded AND
  attributed to the confined app (2026-08-29). What remains unobserved is filesystem
  reaching inside a box, and the crown jewels still have no audit watch.
- **Unconfined apps still see everything.** There is no machine-wide floor; protection
  arrives app by app. Every app not yet through the door keeps full access, and the six
  high-value files are still readable by any unconfined process. Confinement is the plan;
  the coverage count is the honest score.
- **The clipboard is only partly covered.** The box blocks the silent always-on clipboard
  recorder (the real danger). It does not stop a confined app from reading what is on the
  clipboard at the moment it looks. Measured, not assumed.
- **The engine is trusted for its output, not yet audited in its code.** We verified the
  box nixpak builds, from the outside, per app. We have not read all of nixpak's code
  adversarially. The clear-eyes pass already found one real hole it generated (the X11
  leak, now fixed), so this gap is worth closing: captured in `backlog/2026-08-29_nixpak-
  audit.md`, with the keep-or-eject decision as its output.
- **The kernel is the ceiling.** All boxes share one kernel; a kernel exploit beats them.
  Accepted, and the same ceiling any engine would have.
- ~~**Cosmetic**: the wrapper leaves a dead desktop entry that inflates the launchable count
  by one per app~~ — fixed 2026-08-31: an entry with no `Exec` starts nothing and is not
  counted, which is exactly how those masked duplicates are shaped.
- ~~**The confined tree passes the package's OTHER binaries through raw.**~~ Closed
  2026-09-02: the tree ships only the launchers and the commands declared under `cli`;
  anything else is dropped, asserted at build time, and a verifier failure. See the
  playbook's "A boxed package puts nothing else on PATH".
- **The mainProgram divergence has now bitten three times** and should be assumed to have a
  fourth layer. Discord's `bin/Discord` differs from the attribute name `discord`, and that
  gap launched the app unboxed (fixed with `lib.getExe`), then resolved to the plain package
  (fixed with buildEnv priority `-5`), then ran the bwrap wrapper directly from its desktop
  entry, around the journaled launcher (fixed 2026-08-31 by shadowing both names). Each was
  invisible until something downstream depended on the launcher. Any new app whose
  mainProgram differs from its attribute name deserves the launch path checked by hand.

## Versus a Mac, where it stands today

Stronger already in system integrity, update review, rollback, and default-confined apps (a
Mac app outside the App Store is not sandboxed at all). Equal on screen-capture consent.
Weaker in one spot until coverage grows: an app we have not wrapped is unrestricted, where a
Mac would still gate its access to protected folders. The answer is to leave nothing risky
unwrapped, which is what items 1–3 above are.

## The full-coverage plan (2026-08-30)

`2026-08-30_coverage-and-audit-plan.html` is the surgical inventory of everything left,
measured rather than estimated. Its three findings worth carrying here:

- **The coverage denominator is wrong.** 114 desktop entries are only **~74 real apps**:
  21 are Krita file-associations, 7 are LibreOffice components, 4 are KDE settings panels,
  ~8 are helper entries, 3 are shadow duplicates of wrapped apps, and one is not an app.
  Fixing the counter comes before any percentage is quoted again.
- **31 of 60 services rate UNSAFE**, worst first: greetd 9.8, then a wall at 9.6 including
  tailscaled, nix-daemon, udisks2, and — pointedly — our own opensnitchd, osqueryd and
  auditd. Only 35% of services are at an acceptable exposure level. The sweep protects
  exactly the code that can never be boxed.
- **Trust is concentrated in 14,138 lines.** Measured from fetched sources: our door (992),
  way-secure (170), nixpak (1,742), xdg-dbus-proxy (4,270), bubblewrap (6,964). That is
  days of reading, and it is where scrutiny is thinnest. Against it sit ~90M lines
  (kernel, Chromium, Mesa, systemd, glibc) that thousands of people read professionally
  and we will never audit — covered instead by provenance (store verification proves we
  run the audited bits), change review (the update gate), and a continuous inventory of
  all 3,252 closure packages.

## The documents, and what each is for

- **This file** — the living status. Read first, updated as the work moves.
- `2026-08-30_coverage-and-audit-plan.html` — every remaining app to box (in waves, by
  threat), every service to harden, every line to audit, with the measured numbers and
  the standing rule: box everything we can, no matter how small.
- `2026-08-30_app-compatibility-playbook.md` — read before boxing an app: the grant tiers,
  the facts baseline, every trap found live, and the debugging recipe.
- `2026-08-16_app-sandboxing-plan.md` (beside this file) — the design and the reasoning:
  the threat model, the four mechanisms, the S0–S6 phases, and what confinement can and
  cannot catch. Part 4 of the security-plan series (Parts 1–3 in `plans/`).
- `2026-08-28_sandboxing-posture-map.html` (beside this file) — the plain-language visual
  overview: the six gates, the engine trial-and-eject rule, the roadmap. Open in a browser.
- `../outputs/2026-08-29/` — the pilot run evidence: socket-globals proof, the inside-the-
  box probes, and the bugs found while landing it.
- `../../../backlog/2026-08-29_nixpak-audit.md` — the captured (not scheduled) work to
  understand and audit the engine, plus the regression-test companion.
- `../../../modules/features/security/confinement/` — the code: `confinement.nix` (the
  `my.apps` interface and policy) and the way-secure package.

## Update log

- **2026-08-29** — First written. Container door live with Obsidian as the sole confined
  app; the X11 network-isolation fix and the clipboard-claim correction landed the same
  day; the sandboxing documents gathered into this `containment/` directory.
- **2026-08-29 (later)** — The standardized model written down (Rules 1–3) after the
  "confine only third-party-code apps" framing was rejected as too narrow: on this system
  everything is someone else's code, so the line is now the trusted base, not risk
  appetite. Full observability became a requirement of the door rather than a follow-up,
  prompted by the pasta attribution regression. Next-steps reordered to put observability
  before coverage. Landed the same day: local time and the system trust store as box
  baselines, and bus-call logging with its collection gap recorded.
- **2026-08-30** — Discord landed after five more engine fixes (x11 dial with box-private
  satellite, absent-not-blank DISPLAY, the facts baseline, satellite unmuted, stable
  per-app /tmp restoring single-instance behavior). The grant model settled into three
  tiers: facts always, costly by proof, dangerous by decision. All of it recorded in
  `2026-08-30_app-compatibility-playbook.md`, now the read-first document for boxing
  every further app. Thunderbird is next, and is the test that discovery is over.
- **2026-08-30 (later)** — Thunderbird landed as the playbook's test case: declaration
  only, zero new baseline items, keyring unnecessary (Gecko stores in-profile — the one
  prediction that was wrong, in the good direction). Two integration lessons recorded in
  the playbook: buildEnv priority runs backwards (the confined tree now sits at -5), and
  the package must be read back from programs.thunderbird so the customized build is what
  gets wrapped. Three apps confined; the facts tier is closed.
- **2026-08-30 (evening)** — Full-coverage plan built from measured data: the ~74-real-app
  roster in five waves plus special cases (Brave, Steam, Dolphin), the 60-service hardening
  table, and the four-tier audit ledger with real line counts. The 2026-08-28 posture map
  gained a status banner recording that its plan was built, its engine trial passed, and
  two of its claims were corrected.
- **2026-08-31** — The plan's steps 0 and 1 done, and step 0 turned out to be two fixes
  rather than one. The launcher now strips `LD_PRELOAD` and `LD_AUDIT` beside `DISPLAY`,
  and the plan's premise was corrected while proving it: a unit does not inherit the shell
  that spawned it, so the channel is the user manager's environment block, writable by any
  process running as this user. Stripping alone would have changed nothing for Discord,
  because `Exec=Discord` in its desktop entry ran the bwrap wrapper directly and every
  desktop and keybind launch went around the journaled launcher — no unit, no journal
  identity, no stripping. The launcher now shadows the mainProgram name too. The coverage
  counter counts apps instead of desktop entries by three derived rules, so the honest
  reading is **3 of 59, 5%**, with 114 entries printed beside it. Both verified in the
  built closure; **live only after the next `nixos-rebuild switch`.**
- **2026-09-02** — The regression test landed (item 7 under "What is next"). While
  building it: the in-box probe cannot read namespace depth from `NSpid` (a fresh
  `/proc` lists pids relative to the reader), so own-namespace is judged by the size of
  the process table instead, which is what the posture map already measured. The
  verifier also surfaced that each confined tree passes the package's other binaries
  through raw (`obsidian-cli`, `.thunderbird-wrapped`); recorded as an open risk above.
  The 2026-08-31 fixes are live (switched 06:24).
- **2026-09-02 (later)** — That risk closed the same day, and it uncovered a broken
  tool: `obsidian-cli` had not been able to find Obsidian since the app was boxed,
  because the app's socket lived in the box's private runtime dir. Every box now has a
  per-app runtime dir shared with its own helpers, a declaration can name helper
  commands under `cli` (wrapped in the identical box), and the confined tree puts
  nothing else on PATH. Obsidian declares `obsidian-cli`. Both mechanisms verified from
  inside; the CLI itself works against an Obsidian launched after the switch. Details in
  the playbook.
