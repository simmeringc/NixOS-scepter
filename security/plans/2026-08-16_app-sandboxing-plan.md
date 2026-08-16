# 2026-08-16_app-sandboxing-plan.md: application confinement plan (part 4)

_Snapshot: 2026-08-16. Status: PLANNED, no code yet. Part 4 of the security plan:
`2026-08-08_endpoint-security-plan.md` is Part 1 (posture),
`2026-08-08_os-update-security-plan.md` is Part 2 (the update lifecycle),
`2026-08-11_ingest-security-plan.md` is Part 3 (the data lifecycle). This is the runtime
lifecycle: what an application is allowed to touch once it is running._

_The occasion is Part 3's first real scan, which found 67 Obsidian community plugins,
131.5 MB of third-party JavaScript that executes on vault open with unrestricted access
to `$HOME` and the network. Parts 1 through 3 all assume that once code is running as
the user, it can do anything the user can. That assumption is now the largest remaining
hole in the posture._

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
| systemd unit hardening | **29 units score UNSAFE, 3 EXPOSED, 16 OK, 2 SAFE** |
| Immutable system | yes: read-only `/nix/store` plus `storeVerify` |

Two useful facts hide in that table. **Landlock is already active**, which means
unprivileged per-process filesystem restriction is available today with no kernel
change and no new LSM to enable. And **29 unhardened systemd units** is a free, purely
declarative win that needs no new mechanism at all.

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
2. **npm, pip and cargo lifecycle scripts.** Part 1 Layer 5 set `ignore-scripts` for npm
   and pnpm, which covers install time. It does nothing about a dependency's runtime
   behaviour once a project is running, and nothing about pip or cargo.
3. **Electron applications.** Discord and Thunderbird are Chromium plus Node. Their
   internal sandbox protects *them* from web content; nothing protects `$HOME` from
   *them*.
4. **Browser extensions.** Same shape, better internal isolation, and the browser process
   still reads the whole home directory.
5. **Editor and language-server plugins.** Zed extensions, LSP servers, formatters: all
   run in-process or as child processes with full user authority.
6. **Unhardened system services.** 29 UNSAFE units. Lower likelihood than the above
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

An application that cannot reach these does not need to be trusted with them. Options,
in increasing order of friction: move them out of the default path and behind a
Landlock-restricted wrapper; hold them in a keyring unlocked per use; require a hardware
token for the SSH key so a stolen file is inert. The last is the only one that survives a
full compromise, and it is the one worth doing.

## Approach: four mechanisms, used where each fits

There is no single answer here, and picking one and forcing everything into it is how
these projects die.

**systemd unit hardening.** Purely declarative, no new dependency, immediate and
measurable via `systemd-analyze security`. Covers the 29 UNSAFE units and every future
service. `ProtectHome`, `ProtectSystem=strict`, `PrivateTmp`, `NoNewPrivileges`,
`RestrictAddressFamilies`, `SystemCallFilter`. This is the highest return per unit of
effort on the list and it should land first regardless of what else does.

**bubblewrap wrappers for GUI applications.** The tooling already exists in this repo:
`security/airlock/ingest-scan.nix` ships `airlock-ingest-sandbox`, and Part 3 proved it
works, including the three traps (PATH does not survive, `/etc` symlinks do not resolve,
memory caps must be cgroups not rlimits). The hard part for GUI apps is not the sandbox,
it is Wayland, D-Bus, PipeWire and portals: an app in a bubble that cannot open a file
dialog is an app that gets unwrapped within a week.

**Landlock.** Already active. Unprivileged, per-process, no policy files, no daemon. The
natural fit for wrapping a *specific* command (a build, an `npm run`, a plugin host)
rather than a whole desktop application. Worth prototyping precisely because it needs no
system-wide change.

**Flatpak, for specific applications only.** Buys a maintained sandbox profile and
working portals for free, which is exactly the expensive part of the bubblewrap path.
Costs a duplicate runtime and moves those apps outside the nixpkgs closure, which fights
this repo's whole premise. Justified for one or two applications where the portal work
would otherwise be prohibitive, never as the default.

## Execution phases

Each phase is independently useful. S1 alone measurably improves the posture and needs
nothing new.

- **S1, systemd hardening sweep.** Take the 29 UNSAFE units, hardening the ones this
  repo owns first (immich, restic, backrest, opensnitch, the airlock timers), then the
  upstream ones via `systemd.services.<name>.serviceConfig` overrides. Acceptance
  criterion: no unit this repo declares scores above 5.0, and the count of UNSAFE units
  is recorded here before and after. Free, reversible, no runtime risk beyond a service
  failing loudly at restart.
- **S2, crown jewels.** Move the SSH key to a hardware token. Confirm the sops age key
  and KeePassXC database are not readable by an arbitrary user process, or accept and
  document why not. This is the phase that helps even if every later phase is abandoned.
- **S3, Landlock prototype on one command.** Wrap `npm`/`pnpm` so a project's scripts see
  the project directory and nothing else. Small, self-contained, and it targets threat 2
  directly. Proves the mechanism before committing to it.
- **S4, Obsidian.** The highest-risk application gets a bubblewrap wrapper: the vault,
  the config directory, and nothing else in `$HOME`. Expect the Wayland/portal work to
  dominate. Prerequisite already identified in Part 3: do not import
  `.obsidian/plugins/` from the corpus, reinstall from the community store instead, and
  reconsider whether 67 plugins are all load-bearing.
- **S5, the remaining Electron apps.** Discord and Thunderbird, same pattern as S4, by
  which point the portal work is done once and reusable.
- **S6, unscheduled.** AppArmor if the per-app policies turn out to want something
  Landlock cannot express. Browser profile isolation. Flatpak for anything where the
  wrapper cost stays prohibitive.

## What we deliberately skip

| Approach | Why |
|---|---|
| SELinux | Compiled in but not enabled, and enabling it means a policy for the whole system on a distribution that does not ship one. Enormous effort, and Landlock plus systemd covers the realistic threats. |
| Sandboxing everything | A wrapper that breaks file dialogs gets removed. Confine the applications that run third-party code; leave `vlc` alone. |
| A VM per application | Part 3 settled the equivalent question: the cost is real, the containment gain over namespaces is small, and the friction guarantees abandonment. |
| Waiting for a complete design | S1 is free and independent. Shipping it before the rest is settled is strictly better than shipping nothing. |

## What this catches, and what it cannot

- **Caught: a plugin or dependency reading credentials it has no business reading.** The
  central case, and the reason for the plan.
- **Caught: blast radius of a compromised service.** S1 turns "runs as root with full
  filesystem access" into "runs with a private tmp and no home directory".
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
