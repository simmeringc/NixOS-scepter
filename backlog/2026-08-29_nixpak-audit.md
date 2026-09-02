# 2026-08-29_nixpak-audit.md: understand the sandbox engine, audit it line by line

_Captured 2026-08-29. Status: **candidate work, not scheduled.** Occasion: the application
door landed the same day (`my.apps.<name>`, `modules/features/security/confinement/`) on
nixpak as its engine, and the clear-eyes pass immediately found a real hole (the X11
abstract-socket leak, since fixed with pasta). That the engine can generate a
weaker-than-intended box is now a demonstrated fact, not a worry. Subject: how far we
actually trust nixpak, and what would let us trust it further._

## Why this exists

nixpak is a config writer: it turns a short per-app declaration into the long,
low-level bubblewrap command that the kernel and niri then enforce. The security
boundary is the kernel and the compositor, not nixpak, so a bug in nixpak cannot grant
an app a capability the kernel would deny. What it *can* do is silently leave a door
open that we meant to close, which is exactly the X11 leak's shape and exactly the
failure this repo keeps meeting: no error, no effect, reads as fine.

Landing the door verified the engine's *output* (the generated bwrap arguments read by
hand, and the live box probed from inside: jewels absent, clipboard watch refused, X11
refused after pasta). It did not verify the engine's *code*. Those are different
assurances, and the gap between them is what this item closes.

The decision on record is that nixpak is on trial, not adopted, and the `my.apps`
interface survives an engine swap (posture map:
`subsystems/security/containment/2026-08-28_sandboxing-posture-map.html`). This audit is what turns
"on trial" into a verdict, in either direction: keep it with eyes open, or eject to a
first-party engine with the audit as the spec for what that engine must do.

## Two halves, in order

**Half 1: understand it.** Before auditing, be able to explain, in this repo's own
words, how the engine assembles a box. The pieces to trace, all under the pinned source
tree (`nix flake metadata` gives the store path; today the modules are `bubblewrap.nix`,
`dbus.nix`, `launch.nix`, `flatpak-shim/`, `gpu.nix`, `pasta.nix`, and the Go launcher
under `launcher/`):

- How a declaration becomes bwrap arguments, and in what order (the tmpfs-after-bind
  ordering already bit us once; there may be more ordering traps).
- How the D-Bus proxy is wired, and why the proxy has to run inside its own small box
  for the portal identity to work.
- What the flatpak-info shim actually claims, and what a portal trusts it for.
- How the Go launcher spawns pasta and hands it the sandbox's namespace, including the
  race the vendored patch exists to fix.
- The full env and argument path, since that is where a JSON null crashed the launcher.

Deliverable: a short `subsystems/security/` record that a later reader can use to answer
"how does our sandbox actually get built" without re-reading the engine from scratch.

**Half 2: audit it line by line.** With the map in hand, read the security-relevant
code adversarially, hunting for the box that looks closed but is not. Concrete surfaces
to interrogate, seeded by what we already know:

- **Every path that is bound, and its mode.** Is any host path bound read-write that
  should be read-only, or bound at all by default? Does `--dev-bind` reach further than
  the GPU nodes it is meant to?
- **Namespace completeness.** The X11 leak was a shared network namespace. Are there
  other shared namespaces (IPC, PID, UTS, cgroup, time) whose sharing leaks something,
  under any option combination we use?
- **The D-Bus filter.** Is deny-by-default actually deny-by-default, or does some rule
  widen it? Can the allowed portal talk be used to reach a bus name that escapes the box
  (the systemd1 "start a unit outside the sandbox" class of escape)?
- **The flatpak-info shim as a trust claim.** What does asserting a fake app identity
  let an app reach that a genuinely-unsandboxed app could not, if anything?
- **The launcher's own privilege.** Does the Go launcher do anything as a more
  privileged context than the app, that the app could influence?
- **Supply chain.** The input is pinned by commit and hash; confirm the pinned tree
  matches upstream at that commit, and note the vendored passt patch as a thing to
  re-review on every engine bump.

Deliverable: findings recorded like a breach sweep (the protocol already exists,
`protocols/2026-08-23_breach-sweep.md`), each either fixed in `confinement.nix`, worked
around in our policy, accepted with a written reason, or escalated as an eject trigger.

## Scope and non-goals

- **In scope:** the code paths our `my.apps` declarations actually exercise. We use a
  subset of the engine (no wayland-proxy, no transparent pasta, no X11 sockets); audit
  what we run, note what we skip.
- **Not the kernel, not bubblewrap, not niri.** Those are the enforcers and their own
  trust story is separate (and shared by any engine we would build). A kernel escape
  beats every box here; that ceiling is accepted and on record.
- **Not a fork, yet.** The audit informs the keep-or-eject decision; it does not presume
  it. If it ejects, the understanding half doubles as the spec for the replacement.

## What makes this worth scheduling later

The door is about to grow: Discord and Thunderbird next, each `network = true` and
Discord additionally on the audio socket, so every app inherits whatever the engine
gets right or wrong. Auditing once, before the roster grows, is cheaper than auditing a
habit. The counter-argument, and why this is captured rather than scheduled: the output
is already verified from the outside per app, which is the assurance that most directly
covers the failure we care about, so the code audit is defense in depth rather than a
blocker on wrapping the next app.

## Companion worth doing first, cheaply — DONE 2026-09-02

Landed as the build-time launch-chain check plus `confinement-verify` in
`modules/features/security/confinement/`; see the containment status doc, "What is
next" item 7. The paragraph below is what was asked for, kept for the record.


A small automatic test that re-runs the inside-the-box probes (jewels absent, clipboard
watch refused, X11 refused, outbound works) on every rebuild, so the guarantees cannot
silently rot between audits. It is the same idea as the disk-manager collectors' harness
and far cheaper than the audit; it belongs in `confinement/` as a check, and it is the
thing that keeps a passed audit true over time.
