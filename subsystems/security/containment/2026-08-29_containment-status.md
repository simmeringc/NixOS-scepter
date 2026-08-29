# 2026-08-29_containment-status.md: where app containment stands

_Living document, first written 2026-08-29. **This is the one to read first and the one we
keep updating.** It carries the current state of application containment on this machine:
what is confined, what is not, what is next, and the open risks. The dated design and the
run evidence live in the files indexed at the bottom; this file is the running summary that
points at them. Update it in place as the work moves; the update log at the end records
each change so the history stays legible without git archaeology._

## At a glance (as of 2026-08-29)

| | |
|---|---|
| Confined apps | **1** — Obsidian |
| Launchable apps | 116 |
| Coverage | 1/116 (reads 0%: the percentage floors until several apps land) |
| Engine | nixpak (pinned input), on trial, our `my.apps` interface owns the seam |
| Wayland gate | way-secure security-context socket per app, verified stripping the privileged protocols |
| High-value files still exposed to unconfined apps | 6 of 6 (unchanged: the door bounds confined apps, it does not lock the files themselves) |

The headline: the machinery works and the first real app runs inside it, verified from
inside the box. Coverage is low because only one app is through the door. The number that
matters is not the percentage yet, it is that the door exists and is proven.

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

## What is next, in order

1. **Hands-on acceptance of Obsidian** (needs the user, not code): open and save files
   through the dialog, and a week of daily use. A box that gets in the way is a box that
   gets removed, so this week decides whether the policy is right. This is the one open gate
   on calling the pilot done.
2. **Discord**, then **Thunderbird**: the same pattern, each an evening now. Discord adds
   the audio dial for voice; both inherit the network isolation fix.
3. **The deferred earlier phases** (skipped by explicit decision to build the door first):
   the systemd service hardening sweep, the Obsidian plugin triage, and moving the SSH key
   to a hardware token. These are in the Part 4 plan beside this file as S0–S3.
4. **A regression test** that re-runs the inside-the-box probes on every rebuild, so the
   guarantees cannot silently rot. Cheap, and the highest-value next engineering item after
   the roster grows. Flagged in the nixpak-audit backlog item.

## Open risks and honest limits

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
- **Cosmetic**: the wrapper leaves a dead desktop entry that inflates the launchable count
  by one per app; the surface counter should skip those.

## Versus a Mac, where it stands today

Stronger already in system integrity, update review, rollback, and default-confined apps (a
Mac app outside the App Store is not sandboxed at all). Equal on screen-capture consent.
Weaker in one spot until coverage grows: an app we have not wrapped is unrestricted, where a
Mac would still gate its access to protected folders. The answer is to leave nothing risky
unwrapped, which is what items 1–3 above are.

## The documents, and what each is for

- **This file** — the living status. Read first, updated as the work moves.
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
