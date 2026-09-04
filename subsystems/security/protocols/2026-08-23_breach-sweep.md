# 2026-08-23_breach-sweep.md: the am-I-compromised sweep

_Snapshot: 2026-08-23. Status: **PROTOCOL, executed 2026-08-23 and 2026-08-24** (records:
`subsystems/security/outputs/<date>/`). A repeatable, read-only interrogation of the
running system: every layer a compromise would have to touch, checked in about twenty
minutes, no root required. Subject: the whole machine; owns no module._

_The 2026-08-24 run corrected this document in four places: the shm baseline row (Steam,
not Firefox), the taint baseline (`4096`), stage 8 (Brave exists, and `Preferences` is not
an install list), and the escalations block (there is no outbound history to escalate to).
Each correction is a measurement that contradicted a guess, so treat every unverified row
below the same way: re-derive on the run where it matters._

_Corrected again 2026-09-04, after the root reinstall: stage 8 (Brave only, nothing
policy-installed), stage 9's archive path (`~/nixos-logs`), and two limits (LAUREL's
window, the B2 copy)._

## What it answers, and what it cannot

The question "am I breached?" has no provable no. What this sweep delivers instead is the
strongest available bound: the OS bit-for-bit matches what NixOS built, nothing has planted
itself anywhere code starts, every process traces to a binary you chose, and every network
conversation maps to a program you know. After a clean run, being compromised anyway
requires one of exactly three things: a package malicious at its upstream source doing
nothing observable (a perfect sleeper), a memory-only implant (dies at reboot), or an
attacker who defeats the kernel's own reporting while leaving zero artifacts. That residue
exists on every computer; this machine is one of the few where it can be enumerated.

Run it after installing something untrusted, after any event that smells wrong, or
whenever the question starts asking itself.

## Conventions

- Each stage's output goes to `subsystems/security/outputs/<date>/NN-<stage>.txt`, one
  dated directory per run. Only `SUMMARY.md` is committed; the outputs `.gitignore`
  enforces that, so raw dumps (which carry paths and IPs) never reach the public repo.
- The interactive `grep` is ugrep: scripted stages say `command grep`.
- The harness shell sets `NO_BARE_GLOB_QUAL`: no `(N)` glob qualifiers. Loops guard with
  `2>/dev/null || continue` instead.
- Nothing below needs root. The escalations at the end do, and are optional.

## Stage 0: supply-chain anchors

The trust boundary itself: one substituter, one signing key, a read-only store.

```sh
command grep -E 'trusted-public-keys|^substituters' /etc/nix/nix.conf
findmnt /nix/store -o TARGET,OPTIONS        # expect ro,nosuid,nodev
systemctl list-timers --all | command grep nix-store-verify
```

Clean: exactly `cache.nixos.org` with its one key, store mounted `ro`, weekly verify
timer live.

## Stage 1: store integrity

Re-hash every installed file against the hash recorded at build. This is the check no
conventional distro or Mac can run at all. Minutes of hashing; background it.

```sh
nix store verify --all --no-trust; echo "exit=$?"
```

Clean: exit 0 and no `was modified!` lines. The weekly `nix-store-verify` timer is the
standing version of this stage; run it fresh when the question is live.

## Stage 2: persistence points

A breach that survives reboot must land where code starts.

```sh
command cat ~/.ssh/authorized_keys 2>/dev/null            # expect absent or known keys
find ~/.config/systemd/user -maxdepth 1 -type f 2>/dev/null   # expect nothing (all store symlinks)
ls ~/.config/autostart 2>/dev/null                        # expect absent
for f in .zshrc .zshenv .zprofile .profile .bashrc; do
  p="$HOME/$f"; [ -e "$p" ] && printf '%s -> %s\n' "$f" "$(readlink "$p" || echo PLAIN-FILE)"
done                                                      # every one a /nix/store symlink
ls ~/.local/bin ~/bin 2>/dev/null                         # only things you put there
find /etc/systemd/system -not -lname '/nix/store/*' -not -type d   # expect only the dir itself
ls /run/wrappers/bin                                      # the declared setuid set, nothing extra
```

## Stage 3: process origins

Every readable process traced to the binary it runs.

```sh
for p in /proc/[0-9]*; do e=$(readlink "$p/exe" 2>/dev/null) || continue
  case "$e" in /nix/store/*) ;; *) echo "${p#/proc/}  $e";; esac; done   # expect Steam only
for p in /proc/[0-9]*; do e=$(readlink "$p/exe" 2>/dev/null) || continue
  case "$e" in *deleted*) echo "${p#/proc/}  $e";; esac; done            # expect nothing
for p in /proc/[0-9]*; do c=$(readlink "$p/cwd" 2>/dev/null) || continue
  case "$c" in /tmp/*|/dev/shm/*) echo "${p#/proc/}  $c";; esac; done    # expect nothing (bar agent scratchpads)
ps -eo user:16,comm --no-headers | command grep -v '^simmeringc' | sort | uniq -c | sort -rn
```

Clean: the only non-store binaries are Valve's self-updating Steam runtime, and every
other-user process is a daemon this repo declares.

## Stage 4: hook points

Where a rootkit or a launcher hijack would sit.

```sh
ls /etc/ld.so.preload 2>&1                                # expect absent
find /tmp /var/tmp /dev/shm -xdev -type f -perm -u+x 2>/dev/null | head   # browser shm + Steam IPC only
ls ~/.local/share/applications 2>/dev/null                # only entries you can name
ls ~/.local/share/dbus-1/services 2>/dev/null             # store symlinks only
ls ~/.config/environment.d 2>/dev/null                    # store symlinks only
systemctl --user show-environment | command grep -iE 'preload|^LD_'   # expect nothing
command awk -F: '$3==0 || $7 ~ /(ba|z)?sh$/ {print $1, $3, $7}' /etc/passwd   # root, postgres, you
systemctl --user start dotfile-drift-check; sleep 2
systemctl --user show dotfile-drift-check -p Result       # expect success
```

## Stage 5: kernel and sniffers

```sh
command cat /proc/sys/kernel/tainted     # decode below; 4608 is this box's baseline
ss -f link -np | command tail -n +2      # packet sockets; expect one ARP-only (ethertype 2054)
```

## Stage 6: scheduled code

Every timer and running service must map by name to a module in this repo. Anything you
cannot map is the finding.

```sh
systemctl list-timers --all --no-pager
systemctl --user list-timers --all --no-pager
systemctl list-units --type=service --state=running --no-pager --plain
```

## Stage 7: network surface

```sh
ss -tupn state established               # every peer attributed to a process you know
ss -tlnp | sort                          # the full set of listening doors
tailscale status                         # only your own nodes
command grep -rn 'allowedTCPPorts\|allowedUDPPorts\|trustedInterfaces' ~/nixos/modules/features/
```

Read bound against reachable: the firewall is default-deny, so a `0.0.0.0` listener is
only exposed if a module opened its port. Root-owned listeners show no process name
without sudo; name them with the escalation below before calling them findings.

## Stage 8: browser extensions

One Chromium browser since 2026-08-25: Brave (Chrome stood beside it on 2026-08-24 and
was removed the next day). The Firefox probe that stood here — an `extensions.json` walk under
`~/.config/mozilla/firefox/`, which was where the profile lived via a `MOZ_LEGACY_PROFILES`
relocation rather than in `~/.mozilla` — is deleted along with the path it read.

```sh
find ~/.config/BraveSoftware -maxdepth 7 -path '*Extensions*' -name manifest.json 2>/dev/null
```

Do not glob a browser directory that may not exist: the harness shell aborts the whole
command on a failed glob, so `~/.config/brave*` next to a real path silently kills the probe
and reports zero extensions. Name the directories exactly, as above.

**A directory on disk is the install; `Preferences` is not.** `extensions.settings` in
`Preferences` also carries empty `{}` records for extensions this profile has never had —
sync bookkeeping from the signed-in account, which on 2026-08-24 included MetaMask among
others with no code anywhere on the machine. Read the manifest list for what is installed,
and use `Preferences` only to check `location` and `from_webstore` on the ones that are.

Clean: every entry is one Brave Sync restored from the Web Store, and nothing is
policy-installed: `brave.nix` declares no extensions and `/etc/brave/policies/` holds only
`recommended/`. (Until 2026-08-25 Bitwarden was force-installed by managed policy in both
browsers and read as expected-by-policy; a Bitwarden entry is now a Sync or user install
like any other.) Read the permissions, not just the names — the entry that matters is whichever one holds
`<all_urls>` with `cookies` or `scripting`.

## The benign baseline on this box

Findings a run WILL produce that are already explained. Re-derive them only if their
shape changes.

| Observation | Explanation |
|---|---|
| Steam binaries outside the store | Valve's runtime self-updates into `~/.local/share/Steam` by design; games run in its pressure-vessel container |
| Kernel taint `4096` | out-of-tree NVIDIA open module. A `4608` reading adds one logged driver WARN (512), which is per-boot and clears at the next reboot; neither sets the proprietary bit |
| One ARP packet socket | NetworkManager's IPv4 address-conflict detection |
| `/dev/shm/u1000-Shm_*`, `ValveIPCSharedObj` | **Steam and steamwebhelper** shared-memory IPC, own uid. Measured 2026-08-24 by matching each segment to the pid holding it in `/proc/*/maps`. The 2026-08-23 row guessed Firefox and was wrong: the shape outlived Firefox's removal because it was never Firefox's |
| `postgres` has a login shell | NixOS standard, needed for `sudo -u postgres` |
| Immich/Sunshine/Steam bound on `0.0.0.0` | `openFirewall = false`; unreachable, LAN sees only syncthing 22000 and the tailnet |
| An immich listener on a high random port | immich-server's second internal listener beside 2283, renumbered every start (45657 on 2026-08-23, 44907 on 2026-08-24). Confirm by shape, not by number: it answers HTTP |

## Escalations (root, optional)

```sh
sudo ss -tlnp 'sport = :PORT'      # name a root-owned listener
sudo journalctl -p warning -b      # kernel/system warnings this boot
```

**There is no outbound history to escalate to.** This block used to offer
`sudo journalctl -u opensnitchd` as "outbound history (log-only mode records everything)".
Checked 2026-08-24: opensnitchd logs no connection events to the journal, writes no
`/var/log/opensnitchd*`, and keeps only `/var/lib/opensnitch/rules`. ~~laurel's audit logs
rotate roughly every 30 minutes and reach back under a day.~~ (Struck 2026-09-04: LAUREL
holds 256 generations, about two weeks, and Stage 9's archive every completed day; audit
still records no socket payload.) So "what did that binary send"
is answerable only while the program is running, by bounding it live — which is what the
TMOG analysis did. Plan for that before running something untrusted, not after.

## Stage 9: what actually ran, on the day in question

Added 2026-08-25. Stages 0–8 answer "is anything wrong NOW". This one answers "what happened
THEN", which is the question the 2026-08-24 run could not answer and nearly failed on: it
went looking for what TMOG did two days earlier and LAUREL had already deleted it, leaving
journald's thinner copy as the only surviving record by luck.

That gap is closed. Every completed day of audit and non-audit journal is now compressed to
`~/nixos-logs` on the root SSD (since 2026-09-03; the days before the move stay on the vault
at `/mnt/hdd-1/nixos-files/nixos-logs/`) and kept indefinitely
(`subsystems/security/logging/2026-08-25_log-retention-plan.md`). Read either tier through one
command, which resolves the seam itself:

```sh
security-manager logs --since 2026-08-22 --until 2026-08-24 --list   # what covers each day
security-manager logs --since 2026-08-22 --grep <name> --stream audit
```

`--list` reports `archive`, `live`, or **`gone`**. Treat `gone` as a finding about the
SWEEP, not about the day: it means nothing can answer for that date, and a search across it
returning nothing must never be read as "nothing happened".

## Limits

Stated once so the sweep is never oversold. It proves integrity of what is on disk and
absence at every checked point, at the moment of the run. It cannot see inside TLS (bound
the bytes instead, as the TMOG analysis did), cannot detect a source-level compromise
upstream of the build (the 2024 xz backdoor reached nixpkgs before being caught), and
says nothing about the future. Memory-only implants are cleared by the reboot the sweep
should follow when suspicion is real. The standing mitigations for what it cannot see are
the Security Manager quarantine, the weekly store verify, and the app-sandboxing plan
(`subsystems/security/containment/2026-08-16_app-sandboxing-plan.md`), which bounds what a
compromised application could reach in the first place.

**One limit was retired 2026-08-25.** This document used to treat the recorder as volatile
and scoped to the current boot, which was true: LAUREL held 37 hours and journald's audit
copy about four days, so a question asked a week late had no answer at all. Stage 9 replaces
that with a permanent archive. What remains true is narrower and worth keeping straight —
the archive answers *what ran and when*, never *what was in that file* or *what crossed the
wire inside TLS*.

**And a limit was added.** The archive inherits the trust of the host that writes it.
Nothing here defends against a root attacker rewriting a day and its backup together; no
tamper-evidence was added, on the reasoning that a hash manifest the same root can rewrite
is theatre. The B2 copy was the real mitigation, because it was append-only by configuration
(`prune = [ ]` on the hdd1 repo) rather than by permission. _Amended 2026-09-04: restic is
off since 2026-09-02 by decision, so no off-machine copy exists; the archive is exactly as
trustworthy as the root that writes it._
