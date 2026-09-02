# 2026-08-30_app-compatibility-playbook.md: what a box must provide, and how apps break

_Living document, first written 2026-08-30 after landing Discord — which took five
diagnostic layers and produced most of what is recorded here. **Read this before boxing a
new app and before debugging a box that misbehaves.** The status doc beside this file
says where the roster stands; this one says how to grow it. Every entry here was paid for
with a real failure on this machine; none is theoretical. Update in place as new apps
teach new lessons._

## The philosophy that makes boxing generalize

**We never integrate with an app's internals.** No hooks, no patches, no detection of
what the app does. The door only decides what world the app sees: which folders exist,
which devices, which displays, who the machine says the user is. The app then behaves
exactly as its own code dictates inside that world.

The corollary drives every debugging session: **when a boxed app misbehaves, the question
is never "how do we change the app" — it is "what does its world lack."** All five of
Discord's failure layers, and the Electron single-instance bug, were worlds lacking
something the app's code assumed. All were fixed in the door, generalizing to every app;
none required touching an app.

## The three-tier grant model

Every "should apps get X" question lands in one of three tiers:

1. **Facts — everyone, always, no toggle.** World-readable facts about the machine: who
   the user is, the time zone, the machine id, the OS name, trusted certificate
   authorities, fonts, CPU topology, basic tools on PATH. Absence causes insane,
   misleading crashes; presence grants no power (every process on any normal Linux reads
   these). A toggle would imply "off" is legitimate; a night of debugging proved it is
   not. Flatpak's runtime, which has fed sandboxed apps for a decade, is the reference
   answer key for what belongs in this tier, and the baseline now matches it.
2. **Safe but costly — a dial, off by default, granted without agonizing.** The private
   X11 server is the model case: harmless (it terminates at the box boundary) but it
   costs two resident processes per box and can lure apps off the Wayland path. Granted
   when an app proves the need — a crash dump is proof; a guess is not.
3. **Dangerous — a dial, granted reluctantly, each line a real decision.** Files, mic,
   camera, network, and above all the keyring: the Secret Service has no per-app
   compartments, so that grant means "can read every stored secret," and every app
   holding it can read the others' tokens. Keep the keyring list short enough to recite.
   Today it is: Discord.

## The facts baseline (tier 1), itemized

Provided unconditionally by the engine to every box:

| Provision | Why an app assumes it |
|---|---|
| `/etc/passwd`, `/etc/group`, `/etc/nsswitch.conf` | getpwuid(); the X server's allow-local-user rule resolves the uid through these and refuses every client without them |
| `/etc/machine-id` | D-Bus libraries identify the machine by it |
| `/etc/os-release` | "running on <distro>" reporting |
| `/etc/localtime` (host's) | timestamps in local time, not UTC; inherits the machine's zone from one canonical setting |
| CA bundle at `/etc/ssl/certs/ca-certificates.crt` + `SSL_CERT_FILE` | TLS verification for anything reading the system store (Electron bundles its own; Thunderbird and CLI tools do not) |
| `PATH` with coreutils | app launcher scripts shell out to `ln`, `rm`, `mkdir` and die on "command not found" before drawing a window |
| `/sys/devices/system/cpu` (read-only) | Chromium reads CPU topology at startup and SEGFAULTS (139) without it |
| fonts + fontconfig, locale archive | text rendering, `LOCALE_ARCHIVE` |
| stable per-app `/tmp` | see the single-instance trap below — the one baseline item that must be per-app-stable, not per-launch |

## Known app-assumption traps, each found live

**Electron single-instance detection needs a stable `/tmp`.** The framework's "am I
already running" marker is a socket in `/tmp`, pointed at by symlinks in the profile
(`SingletonSocket`, `SingletonLock`, `SingletonCookie`). A fresh tmpfs per launch means
no launch ever finds the previous one's socket, so every activation boots a whole new
instance — found live as 9 Obsidians and 3 Discords sharing one profile, a corruption
risk as well as a mess. The engine therefore mounts a per-APP directory
(`$XDG_RUNTIME_DIR/confined-tmp-<name>`) at `/tmp`: stable across that app's launches,
invisible to other apps, destroyed at logout. The marker lifecycle is entirely the app's
own (created at start, deleted by its own clean shutdown, stale ones disregarded by the
successor after a liveness check, secret re-minted per instance); the door touches none
of it — it only stopped swapping the ground out from under it.

**Native modules may demand X11 unconditionally.** Discord's `discord_utils.node` calls
`XQueryExtension` on whatever `XOpenDisplay` returned, without checking — minidump-proven
(`libX11 XQueryExtension` ← `discord_utils.node`, SEGV at 0x968, a field read off a NULL
Display). No environment setting survives that; the app must find a WORKING display. The
`x11` dial answers it with a box-private xwayland-satellite bridging to the box's own
security-context Wayland socket: X exists, and everything reachable through it ends at
the box boundary. The host X server — where other clients' keystrokes live — stays
invisible.

**`DISPLAY` must be ABSENT, never blank.** Blank is the poisonous middle state: native
code gates its X path on the variable existing (`getenv != NULL`), so `DISPLAY=""`
passes the gate and then libX11 crashes parsing an empty display name. Pure-Wayland
setups work because theirs is unset. nixpak's env cannot unset (a JSON null panics its
launcher), so the journaled launcher strips it with `UnsetEnvironment=DISPLAY`; the x11
shim then sets the private `:9` when that dial is on.

**Launch the package's mainProgram, never `bin/<attrname>`.** nixpak wraps the
mainProgram; a package whose mainProgram differs from its attribute name (discord ships
`bin/Discord` wrapped beside `bin/discord` raw) leaves the RAW binary reachable — and the
first Discord attempt ran unsandboxed while the registry counted it protected. A security
report claiming coverage it does not have is worse than no report. `lib.getExe`
everywhere; the two cannot drift.

**Never silence a component the app depends on.** The first x11 shim sent satellite's
output to /dev/null; satellite died instantly (no Xwayland on PATH) and the silent death
cost a full debugging round while the identical downstream crash pointed elsewhere.
Dependencies log to stderr, which the journaled launcher routes to the journal.

**X servers enforce identity.** Even a box-private X server refuses all clients when it
cannot resolve uid → username ("Authorization required, but no authorization protocol
specified"). This is the trap that made the facts baseline non-negotiable: a NULL display
with a working server two feet away.

**buildEnv priority runs BACKWARDS from intuition: lower numbers win.** Default is 5,
hiPrio is -10. The confined tree's first "priority 6" therefore LOST to the plain
package, and /etc/profiles/bin/thunderbird resolved to the raw unsandboxed binary while
the registry counted the app protected — the discord wrong-binary trap reproduced one
layer up. The door's trees sit at -5: below focus-app's hiPrio entries (-10), above
plain installs (5). **Check the launch chain before launching** — read the profile
binary, confirm it is the journaled launcher, confirm its exec target contains
BUBBLEWRAP_ARGS. Thirty seconds, and it has now caught this class twice.

**Self-matching process patterns keep killing the automation shell.** Any
`pkill -f <pattern>` where the pattern text appears in the shell's own command line
kills the shell mid-script (four times in two nights). Write patterns with a character
class — `pkill -f '[.]thunderbird-wrapped'` — which matches the target but not its own
literal text.

**A helper command cannot reach a boxed app from outside the box.** `obsidian-cli`
finds Obsidian through a socket in `$XDG_RUNTIME_DIR`; the boxed Obsidian created that
socket inside its private runtime dir, so the CLI on the host reported "unable to find
Obsidian" from the day the app was boxed (found 2026-09-02, while deciding what to do
about raw binaries on PATH). Two engine changes answer it, and both generalise. Every
box now has a per-app runtime dir (`$XDG_RUNTIME_DIR/confined-run-<name>`, bound over
`$XDG_RUNTIME_DIR` inside, the finer doc/bus/socket binds landing within it), the same
shape as the per-app `/tmp`: session-scoped, shared by the app and its own helpers,
invisible to every other app and to the host's sockets. And a declaration may name
helper commands under `cli = [ ... ]`; nixpak wraps each in the identical box
(`extraEntrypoints`), a shim strips the three environment names, and the helper sees
the app's socket because it shares the app's runtime dir. Verified: two instances of
the same box see each other's runtime-dir entries; the host sees them under the
per-app directory and nowhere else.

**A boxed package puts nothing else on PATH.** The confined tree ships exactly the
launchers and the declared `cli` commands. Before 2026-09-02 it passed the package's
remaining binaries through raw (`obsidian-cli`, Thunderbird's `.thunderbird-wrapped`),
unboxed, on PATH beside the boxed app, which is the false coverage the door exists to
prevent. Now dropped by construction, asserted by the build-time check, and a failure
in the verifier. The consequence for a multi-program package (calibre ships four): its
other programs are absent from PATH and their menu entries do nothing until each is
declared, either under `cli` (same box) or as its own app. That is the decision being
forced rather than hidden.

**nixpak argument-order trap (on record from the first night, restated because it will
recur):** binds are emitted BEFORE tmpfs mounts, so a tmpfs on a parent path silently
masks every bind beneath it. Never tmpfs `$HOME`; only tmpfs scratch paths that contain
no binds.

## The debugging recipe, in the order that worked

1. **Read the app's own journal first:** `journalctl --user -t confined-<name>`. Both
   its stdout and the bus-filter's denied-call log land there. Half of Discord's layers
   were visible in it once launches went through the journaled launcher.
2. **A crashing Chromium app leaves minidumps.** Walk them; do not guess:
   `nix build nixpkgs#breakpad`, then `minidump_stackwalk <dump>` against
   `~/.config/<app>/module_data/crashlogs/` or `Crashpad/completed/`. The faulting
   module + offset names the subsystem. Resolve an offset to a function with `nm -D` on
   the exact library from the dump and take the greatest symbol ≤ offset.
3. **Probe inside the app's exact box.** Eval the nixpak wrapper's `export` lines, set
   `NIXPAK_APP_EXE` to a store bash, exec the nixpak launcher with `-c`. PATH must carry
   store-path coreutils; `/run/current-system` is not bound inside. This is how "what
   does its world lack" gets answered by looking rather than reasoning.
4. **Replicate the failing context, not a convenient one.** Four wrong theories in one
   night shared a cause: testing in a context (root shell, host env) that differed from
   the failing one (the unit, the box, the renderer). The invariance of a failure across
   attempted fixes is itself the signal that the wrong layer is being fixed.
5. **When killing app process trees from the automation shell: zsh does not word-split
   unquoted variables.** `kill -9 $PIDS` passes one glued argument and kills nothing,
   silently. Pipe pids through `xargs -r kill -9`, and never build exclusion filters
   with substring `grep -v $$`.

## Per-app notes

- **obsidian** — clean through the door; needed only vaults + config + gpu. The
  reference case for "declaration only". Since 2026-09-02 also `cli = [ "obsidian-cli" ]`,
  the reference case for a helper in the same box (see the trap above). Note the CLI
  finds only an Obsidian launched after that change: the running instance must be
  relaunched once for its socket to land in the shared runtime dir.
- **discord** — needed tier-2/3 grants (x11, audio, camera, keyring) and drove the
  facts baseline into existence. Its own header comment carries the full fault list.
- **thunderbird — LANDED 2026-08-30, the playbook test.** Score: the facts baseline
  held (zero new baseline items needed); the x11 prediction was right (not needed); the
  keyring prediction was WRONG in the good direction — Gecko keeps mail passwords inside
  the profile (logins.json + key4.db), which homeRw covers, so no dangerous grant at
  all. Its two wrinkles were both integration, not compatibility: the package must be
  read back from `config.programs.thunderbird.package` (a customized build with baked
  autoconfig — wrapping stock would strip the declarative mail setup), and the priority
  trap above. Needed grants: profile dir, gpu, and `dbusOwn` of
  `org.mozilla.thunderbird` + `.*` for Gecko's single-instance remoting (verified:
  second launch reuses, count 1 -> 1). Verdict: discovery is over for the facts tier;
  remaining per-app work is grants and packaging integration.
