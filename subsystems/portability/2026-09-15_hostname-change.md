# 2026-09-15_hostname-change.md: renaming this machine to `nixos-scepter`

_Written 2026-09-15. Status: **PLAN, not executed.** Nothing below has run; the machine is
still `nixos`. Every count and file:line was read out of the repo and the live system on the
day of writing; re-grep before executing rather than trusting the numbers._

_Scope is the full rename: the host declaration, the code that hardcodes the old name, the
network identity, the on-disk directories on the SSD and both backup drives, the vault
manifest, and the prose. Decided 2026-09-15 to do all of it at once rather than rename the
system and leave the storage layer on the old name, because the machine is six weeks old
(installed 2026-08-05, root reinstalled 2026-09-03) and the host-named state it has
accumulated is the smallest it will ever be._

_Reviewed 2026-09-15 with fresh eyes against the live system, and amended throughout from
what that found. The additions: "What the rename does not touch" (the TPM2 seal survives
because the enrolment skips PCR 4, which was the one genuine worry); Part 5, a class the
plan had missed entirely; state that copied the hostname at first run and never re-reads
it, of which Syncthing's device name is the live case; the re-verify exclusions in Part 6
without which the manifest diff reads as thousands of false differences; and an order for
the rollback, which was reversible in both halves but only in one sequence. Corrected: the
log-archive timer is a system unit and the plan gave a `--user` command, hedged. The name
itself was separately challenged and upheld that day; it has changed twice since regardless,
which is what the amendment below and the Scope section record._

_**Amended 2026-09-16: the target name is `nixos-scepter`, and the numeric scheme it replaces
is dead.** The plan spent 2026-09-15 and 2026-09-16 targeting `174-nixos-26` and then
`178-nixos-26`; both are history and neither survives below. Rewritten throughout, including
Part 6's `sed` rules and the verification commands, and still not executed. Two things the new
name changes rather than merely renames: it needs **no quoting** as a Nix attribute, where the
digit-leading names did. The Mac has **already** moved to `macos-lodestar`,
verified on the tailnet the same day, so this box is the half of the scheme still outstanding
(Part 3)._

_Portability's other records replace the hardware under a fixed identity
(`2026-08-19_machine-rebuild.md`) or the root disk under it
(`2026-09-03_root-reinstall.md`). This one changes the identity and leaves the hardware
alone: the case `2026-08-19_machine-rebuild.md` set aside when it said to keep the hostname
`nixos` on a same-machine reinstall._

## Scope

The machine is named `nixos`. It becomes `nixos-scepter`, under the scheme `<os>-<codename>`:
the operating system it runs and a per-machine codename that does not name the hardware. **The Mac has already moved**: it is `macos-lodestar` on the
tailnet as of 2026-09-16, read back from `tailscale status` on this box. Once this rename
runs the tailnet reads `nixos-scepter` and `macos-lodestar`, and nothing on it is named after a
model year.

**The numeric scheme is abandoned, 2026-09-16.** This plan targeted `174-nixos-26` on
2026-09-15, matching the Mac's then-new `174-macbook-26`, and `178-nixos-26` for a few hours
on 2026-09-16 when the number was split per machine. Both are history, recorded here only so
a reader who remembers them knows they were dropped rather than missed.
`<number>-<machine>-<year>` is not a scheme this repo uses.

**What the codename changes beyond the string.** The numeric names led with a digit, which
made the Nix attribute illegal unquoted and pushed a quoting rule through the host file, the
flake references, the verification commands and the multi-host template. `nixos-scepter` is a
plain identifier, so that whole class of care disappears: see the next section.

Not covered: the git repository (`simmeringc/NixOS-scepter` on GitHub) and the local checkout
(`~/nixos`), which are named for the operating system and the repo, not for this machine.
That distinction runs through the whole plan and is the thing most likely to be got wrong:
**`nixos` the OS, `nixos` the repo, and `nixos` the host are three different things wearing
one word, and only the third is being renamed.**

## Is the name legal

Yes on both sides, and unlike the numeric names it needs no special handling on either.
Re-checked 2026-09-16 against the new name; the outputs below are that run.

**As a hostname.** NixOS types `networking.hostName` as
`strMatching "^$|^[[:alnum:]]([[:alnum:]_-]{0,61}[[:alnum:]])?$"`. `nixos-scepter` leads with
a letter and is alphanumeric with one interior hyphen, so it satisfies the type outright,
without leaning on the RFC 1123 relaxation the digit-leading names needed:

```
$ nix eval --impure --expr 'with import <nixpkgs> {}; \
    (lib.types.strMatching "^$|^[[:alnum:]]([[:alnum:]_-]{0,61}[[:alnum:]])?$").check "nixos-scepter"'
true
```

12 characters, well inside the 63-character limit. `macos-lodestar` is 13 and legal on the
same terms.

**As a Nix attribute, unquoted.** A Nix identifier is `[a-zA-Z_][a-zA-Z0-9_'-]*`: a leading
letter and an interior hyphen are both fine, and only the leading digit was ever the problem.

```
$ nix eval --impure --expr '({ a.nixos-scepter = 1; }).a.nixos-scepter'
1
```

So the host file declares `flake.nixosConfigurations.nixos-scepter` with no quotes, and
`~/nixos#nixos-scepter` works on the command line as it always did. **The quoting this plan
used to require is gone from it entirely**: a quoted attribute name anywhere below is a
leftover, not an instruction.

## Part 1: the host declaration

Two files change and both are renamed. `mkHost` takes the hostname and the hardware path as
explicit arguments, so nothing else under `modules/` has to know.

| file | change |
|---|---|
| `modules/hosts/nixos.nix` to `modules/hosts/nixos-scepter.nix` | `flake.nixosConfigurations.nixos-scepter`, `hostname = "nixos-scepter"`, `hardware = ../../hardware/nixos-scepter.nix` |
| `hardware/nixos.nix` to `hardware/nixos-scepter.nix` | content unchanged; it is the disko layout plus the generated scan |

```nix
  flake.nixosConfigurations.nixos-scepter = config.flake.lib.mkHost {
    hostname = "nixos-scepter";
    hardware = ../../hardware/nixos-scepter.nix;
```

**Both renames must be committed before the rebuild: staging is not enough.** The flake
only sees tracked files, so an untracked rename is invisible to `nixos-rebuild` and the error
names the missing attribute, not the missing file. `git mv` stages the rename in one step,
but a rename left merely staged can be dropped by a parallel session's index activity in this
working tree, and Nix would then see two deletions and no additions: the host disappears from
`nixosConfigurations` with nothing erroring. Commit immediately and confirm:

```sh
git ls-files --error-unmatch modules/hosts/nixos-scepter.nix hardware/nixos-scepter.nix
```

The host file's header explains why it is named `nixos.nix` and not `default.nix` (dendritic
convention: `default.nix` and `flake.nix` are entry points and are not auto-imported). That
reasoning survives verbatim; only the filename in it changes.

## Part 2: the four hardcoded references that break

These do not fail at the rebuild. Three of the four fail later, quietly.

| # | file:line | what it is | how it fails |
|---|---|---|---|
| H1 | `security-manager/suite.sh:688` | `HOSTS_REL="modules/hosts/nixos.nix"` | `declared_value` seds a file that no longer exists and returns empty, so **every** host toggle reads as unset and `security-manager config`/`overview` reports module defaults as the running posture. False green, no error. |
| H2 | `security-manager/update-pipeline.nix:69` | `flakeHost` default `"nixos"`, not overridden in the host file | Airlock's weekly unattended `security-manager pull` builds `nixosConfigurations.nixos`, which stops existing. Fails on a timer, not in front of you. |
| H3 | `dev/shell/zsh.nix:110` | the `nr` alias, `--flake ~/nixos#nixos` | The daily rebuild command. Fails loudly the first time, so this one is only an annoyance. |
| H4 | `nix-init.sh:26-45` | `HW_FILE="$REPO_DIR/hardware/$(hostname).nix"`, generated **if missing** | Self-correcting by design, and dangerous for exactly that reason. See below. |

**H1 is the one to be careful about.**

```sh
declared_value() {
  sed -n "s/^[[:space:]]*${1//./\\.} = \([^;]*\);.*/\1/p" "$REPO/$HOSTS_REL" | head -1
}
```

A missing file makes `sed` write to stderr and produce nothing on stdout. The caller sees an
empty value, which is exactly what it sees for a toggle the host legitimately leaves at its
module default. Nothing downstream can tell the two apart. This is the accepted-but-ignored
shape that recurs in this repo: no error, no effect.

**H4 touches the recovery path.** `nix-init.sh` generates a hardware scan only when
`hardware/$(hostname).nix` is absent. Change the hostname without renaming the hardware file
and a bootstrap run finds no `hardware/nixos-scepter.nix`, runs
`nixos-generate-config --show-hardware-config`, writes a fresh scan **with no disko layout in
it**, git-adds it, and rebuilds. The root disk's LUKS2/btrfs declaration would be silently
replaced by a generated by-uuid filesystem scan. Part 1's second rename is what prevents
this; never do one rename without the other.

`rotate-keys` needs no change: `key-rotation.nix:62` exports
`NIXOS_HOST=${config.networking.hostName}`. `security-surface.sh:27` reads
`/proc/sys/kernel/hostname`. Both follow.

## What the rename does not touch

Checked on 2026-09-15 rather than reasoned about, because each of these is a plausible worry
that would otherwise cost someone an hour mid-rename.

| thing | why it is safe |
|---|---|
| **TPM2 auto-unlock at boot** | enrolled against PCRs **0+2+7 and deliberately not PCR 4** (`boot/tpm2-unlock.nix:20-22`). The hostname rides inside the UKI in the generation label, which is a PCR 4 measurement, so the seal does not break and the box still boots without a passphrase |
| Secure Boot / sbctl | keys are enrolled in firmware; the rename changes what is signed, not what signs |
| LUKS2 root and vault | passphrase and TPM policy, no hostname input |
| the sops age key | standalone by deliberate design (`.sops.yaml`), and the secrets are keyed `restic:` / `vault:` / `sops:`: nothing hostname-keyed |
| mDNS / `nixos.local` | avahi is explicitly off (`network/sunshine.nix:153`), so no such name exists to chase |
| `flake.homeConfigurations.simmeringc` | the standalone Home Manager entry point is keyed by **username** (`hosts/home.nix:34`), not hostname |
| `/etc/machine-id` | a separate identifier the rename does not touch |
| Taildrop's landing directory | `~/inbox` via `xdg.userDirs.download` (`network/taildrop.nix:37`), no host-named path |
| B2 buckets `simmeringc-ssd1` / `simmeringc-hdd1` | named for the user and the **disk**; also deleted |
| `nixos-manager` generation subjects | `/var/lib/nixos-manager/subjects.tsv` is keyed by commit hash |

**Archived logs keep the old hostname, and should.** Every line under `~/nixos-logs` and in
the vault's journal exports carries `_HOSTNAME=nixos`. That is what the machine was called
when they were written; do not rewrite them. The consequence to know about is that any later
search filtering on hostname splits at the rename date and needs both names.

## Part 3: network identity

No repo edits here. This is what has moved by the time the rebuild finishes: and one thing
that has already moved without it.

**Tailscale, this box: the OS hostname is the input, so do not touch the console.** The node
reports `HostName: "nixos"` today, giving `nixos.tail-example.ts.net`. tailscaled reports the
OS hostname at start, so the machine name follows to `nixos-scepter` and MagicDNS becomes
`nixos-scepter.tail-example.ts.net` on its own. The exception is a name set by hand in the admin
console, which **pins** the machine name and wins over the OS from then on. Nothing is pinned
today (confirm with `tailscale status --json` rather than assuming) and renaming there
instead of letting the rebuild carry it would pin this node's name permanently, which is the
opposite of what a config-declared hostname is for. Console work here is a read, not a write:
open the machine list only to check the rename landed and the old `nixos` name is released.

**Tailscale, the Mac: already `macos-lodestar`, nothing to do.** Read off this box on
2026-09-16; `tailscale status` shows the peer as `macos-lodestar` at
`macos-lodestar.tail-example.ts.net`, so the Mac half of the scheme has landed and
`174-macbook-26` is released. That is this node's **third** name in two days:
`174-macbook-pro-2024` to `174-macbook-26` on 2026-09-15
(`../network/2026-09-03_tailnet-and-tailcat.md`) to `macos-lodestar` on 2026-09-16. **That
record's tailnet table still says `174-macbook-26` and is stale today**, independently of
this plan; it heads Part 7's Mac sweep. What remains on the Mac is
client-side and belongs to this box's rename rather than its own: the SSH targets, aliases
and Moonlight host below, none of which can be corrected until `nixos-scepter` exists.

**Tailnet lock is unaffected on both machines and needs no re-signing.** The lock signs the
node key and a rename does not rotate it. Worth stating because the rejoin procedure in
`../network/2026-09-03_tailnet-and-tailcat.md` is the reflex for anything touching a node's
identity and it does not apply here, and because the Mac is the tailnet's other **signing
node**: a reinstall silently drops signer status, but a rename does not, and the two must
not be confused.

**Off-machine follow-ups**, all on the Mac:

- Tailscale SSH targets and shell aliases pointing at `nixos.tail-example.ts.net`, which
  becomes `nixos-scepter.tail-example.ts.net`.
- Moonlight's saved host. Sunshine's tile is named from the hostname so the entry renames
  itself; the **pairing survives**, being keyed by client certificate rather than by name
  (`../remote-desktop/2026-08-17_pairing-runbook.md`).
- Taildrop, which addresses by machine name.

**No action on this machine:** `/etc/hosts` carries `127.0.0.2 nixos` and is regenerated by
the networking module on the rebuild.

## Part 4: the on-disk directories

This is the half that was nearly deferred and should not be. The state is small now and
every week of logs makes it larger.

### What is host-named and what only looks it

| path | named for | rename |
|---|---|---|
| `~/nixos-logs` | the **host** (`log-archive.nix:80` says so) | yes |
| `/mnt/hdd-1/nixos-files/` | the host's files, one of 20 top-level vault folders | yes |
| `<drive>/nixos-files/nixos-logs/` | the **host** | yes |
| `<drive>/nixos-files/nixos-claude/` | this host's `~/.claude` | yes |
| `<drive>/nixos-files/nixos-install-cache/` | this host's install cache | yes |
| `<drive>/nixos-files/nixos/` | the **repo** (`~/nixos`), a git checkout | **no** |
| `<drive>/nixos-files/drive-boot-keys/` | this machine's disks, not the host name | no |
| `/var/lib/nixos` | stock NixOS state (uid/gid maps): the **OS** | **no** |
| `/var/lib/nixos-manager` | the **app** `nixos-manager` | **no** |
| B2 buckets `simmeringc-ssd1` / `simmeringc-hdd1` | the user and the **disk** | no (and both are deleted) |

The last four are the trap. A blanket `nixos` to `nixos-scepter` sweep over the filesystem
breaks stock NixOS state and an app's state directory. Rename by the list, never by pattern.

### The target layout

Recommended, **D1**: one host-named level, plain names beneath it.

```
/mnt/hdd-1/nixos-scepter/
├── drive-boot-keys/     (unchanged name)
├── nixos/               (unchanged: the repo checkout)
├── claude/              ← was nixos-claude
├── install-cache/       ← was nixos-install-cache
└── logs/                ← was nixos-logs
```

and `~/nixos-logs` to `~/nixos-scepter-logs` on the SSD, which keeps the pairing that
`log-archive.nix:80` documents legible from either side.

The alternative considered, **A1**: prefix every child instead
(`nixos-scepter-files/nixos-scepter-logs/`). Rejected: it repeats the host name at a level
where the parent has already said it, and the repo has made this call twice before on the
same reasoning: a run directory is named by the date alone because the parent says what was
run, and the T7's `unencrypted/` level was dropped at the lock for being a name the parent
already implied. `nixos-scepter-files/` is also 19 characters of prefix on every path in the
manifest.

**Confirm D1 before executing Part 4.** It sets every path below and in the sweep, and
reversing it after the manifest is rewritten costs the whole part again.

### The three copies, in order

1. **The SSD** (`~/nixos-logs`). It is a **system** unit, not a user one
   (`log-archive.nix:142,171` declare `systemd.services.log-archive` and
   `systemd.timers.log-archive`; `systemctl list-timers` confirms). Stop it, move, then
   change both defaults, then rebuild, and only then start it again:

   ```sh
   sudo systemctl stop log-archive.timer
   mv ~/nixos-logs ~/nixos-scepter-logs
   # …edit the two defaults, rebuild (execution order step 7)…
   sudo systemctl start log-archive.timer
   ```

   The restart comes after the rebuild on purpose: started earlier, the service still holds
   the old default and recreates `~/nixos-logs` behind you.

   The two defaults are the option at `log-archive.nix:70` and the independent copy at
   `suite.sh:925`: the comment at `log-archive.nix:80` says outright that these carry the
   same default separately and must change together. Do not leave one behind: they disagree
   silently, and the archive writes to one path while `security-manager logs` reads the
   other.

2. **The HDD vault** (`/mnt/hdd-1/`). A same-filesystem rename, so it is instant and costs no
   space:

   ```sh
   mv /mnt/hdd-1/nixos-files /mnt/hdd-1/nixos-scepter
   cd /mnt/hdd-1/nixos-scepter
   mv nixos-claude claude
   mv nixos-install-cache install-cache
   mv nixos-logs logs
   ```

   Then `my.security.keyRotation.syncTargets` in the host file, whose first entry is
   `/mnt/hdd-1/nixos-files/nixos` to `/mnt/hdd-1/nixos-scepter/nixos`. A missing sync target is
   **reported and skipped, not failed** (`key-rotation.nix`, the `syncTargets` description),
   so a stale path here means the next rotation leaves that drive holding a `secrets.yaml`
   only the retired age key can open: and says so in a line that is easy to read past. This
   is the single highest-consequence path in Part 4.

3. **The T7**: deferred, and it blocks "done". The drive is not connected (absent from
   `lsblk` on 2026-09-15) and its copy lives inside the Cryptomator vault `encrypted/`, whose
   filenames are encrypted on disk. The renames must happen **through the mounted virtual
   folder**, which means unlocking the vault, which happens on the Mac
   (`../storage/2026-09-04_t7-lock.md`). Same three `mv`s as the vault, plus the second
   `syncTargets` entry:
   `…/Cryptomator/mnt/encrypted/nixos-files/nixos` to `…/encrypted/nixos-scepter/nixos`.

   Until this runs, the two drives disagree about their layout and the rotation's T7 target
   is a path that does not exist. Carry it as an open item in the handoff notes, which already
   tracks exactly this kind of pending physical step.

## Part 5: state that copied the hostname and will not follow

Parts 1 to 4 deal with everything that *derives* the hostname at runtime, and those follow
the rename on their own. A separate class does not: an application that read the hostname
**once, at first start**, wrote it into its own state, and never looks again. Nothing in the
config points at these and no rebuild corrects them.

**They are found by grepping state, not by reasoning about it.** The sweep that found the two
below, re-run after the rename to catch anything installed since:

```sh
for d in ~/.config ~/.local/state ~/.local/share; do
  command grep -rlE '(name|device|host|hostname)[^a-zA-Z0-9]{1,4}"?nixos"?' "$d" 2>/dev/null \
    | command grep -vE '/nix/store|\.git/|-logs/'
done | sort -u
```

| what | where | effect | fix |
|---|---|---|---|
| **Syncthing device name**, literally `nixos` | `~/.local/state/syncthing/config.xml` | the phone keeps seeing this machine as `nixos` forever; Syncthing takes the name from the hostname at first start and never re-reads it | Web UI, Actions, Settings, Device Name, or edit `config.xml` with the daemon stopped |
| **Sunshine Web UI username**, `nixos` | `~/.config/sunshine/sunshine_state.json` (`username`) | none: it is a login credential that happens to equal the old hostname, not a display name | optional, and a Web UI action; leave it if you would rather not re-learn the login |

Syncthing is the one that matters and it is cheap to fix now: `my.network.syncthing.enable`
is on (KeePassXC database and notes, with the phone) but **no folders are configured yet**
(`config.xml` holds one empty folder template), so today the wrong name is only confusing.
Once folders exist, a device named for a machine that no longer answers to that name is the
kind of thing that gets debugged twice.

Sunshine's *display* name is a different field and does follow the rename: `sunshine_name` is
unset in `~/.config/sunshine/sunshine.conf`, so Sunshine falls back to the hostname at
runtime and the Moonlight tile renames itself. Pairing is stored in `named_devices` keyed by
client certificate, so it survives. Both verified 2026-09-15.

## Part 6: the vault manifest

**Correcting an estimate made earlier in this plan's drafting:** the manifest does not need
regenerating, and the "1.58 TB re-hash" figure that argued against the whole rename was
wrong. `/mnt/hdd-1/nixos-scepter/2026-09-04_vault-manifest.sha256` is 316,295 lines of

```
9e44af8291541e6a545472cbc356e64274258cef563928aeb50a5e04dcfde2ae  ./nixos-files/drive-boot-keys/luks-header-hdd-1_2026-09-03_141806.img
```
:
a hash and a path relative to `/mnt/hdd-1/`. A directory rename changes the path and not
the bytes, so the hashes carry forward unchanged and the fix is a text rewrite of 57 MB,
which takes seconds.

**Do not rewrite the 2026-09-04 file in place.** It is a dated record of what the drive held
on that day, at the paths it held them at; editing those paths would make it assert a layout
that did not exist on its own date. Write a new one beside it and leave the original:

```sh
cd /mnt/hdd-1/nixos-scepter
TODAY=$(date +%F)                    # the new manifest is dated the day the rename runs
sed -e 's|  \./nixos-files/nixos-logs/|  ./nixos-scepter/logs/|' \
    -e 's|  \./nixos-files/nixos-claude/|  ./nixos-scepter/claude/|' \
    -e 's|  \./nixos-files/nixos-install-cache/|  ./nixos-scepter/install-cache/|' \
    -e 's|  \./nixos-files/|  ./nixos-scepter/|' \
    2026-09-04_vault-manifest.sha256 > "${TODAY}_vault-manifest.sha256"
```

The new file takes **the date it is written**, not this plan's date: it is a dated record of
what the drive held at the paths it holds them at, and this plan is executed some time after
2026-09-15. `$TODAY` carries that date through the verification below; set it by hand if you
come back to verify in a later shell.

Order matters: the three specific prefixes must run before the general `nixos-files/` one, or
the general rule consumes them and `nixos-logs` survives one level down. The two leading
spaces are part of the sha256sum format and anchor the match to the path field, so a hash
that happens to contain the string cannot be hit.

Verify the rewrite before trusting it: the counts must match and no old path may survive:

```sh
wc -l 2026-09-04_vault-manifest.sha256 "${TODAY}_vault-manifest.sha256"   # equal, 316295
command grep -c 'nixos-files' "${TODAY}_vault-manifest.sha256"            # 0
cut -c1-64 2026-09-04_vault-manifest.sha256 | sort | sha256sum            # must equal…
cut -c1-64 "${TODAY}_vault-manifest.sha256" | sort | sha256sum            # …this
```

The last pair proves the hash column is untouched, which is the whole claim being made.

_Both the rewrite and the ordering warning were tested on 2026-09-15 against 2,000 real
manifest lines plus a hand-built edge case: correct order rewrote all five child paths and
left `nixos-files/nixos/` as `nixos-scepter/nixos/` (the repo checkout, keeping its name),
with zero residual `nixos-files`, equal line counts and an identical hash column. Running the
general rule first left `nixos-scepter/nixos-logs/`, which is the failure it warns about._

**Then re-verify for real, once.** A carried-forward manifest asserts the paths are right and
inherits the 2026-09-04 evidence for the contents; it is not itself proof the drive still
reads clean. The procedure exists (`t7-manifest.service`, the detached user unit from
`../storage/2026-09-04_t7-lock.md` step 1) and the vault side took 2 h 50 at 170 MB/s. Run
it overnight after the rename and diff it against the rewritten file. Note in the new
manifest's first line that its hashes are carried forward until that run confirms them.

**Re-run it with the same exclusions or the diff is meaningless.** The 2026-09-04 manifest
covers exactly four children of `nixos-files/` (`drive-boot-keys`, `nixos-claude`,
`nixos-install-cache`, `nixos-logs`) and deliberately contains **no** `nixos-files/nixos/`
lines (the repo checkout, excluded by `../storage/2026-09-04_t7-lock.md` step 1, which
compares it by git instead) and **no** line for the manifest itself. A naive re-run walks
both of those back in and reports thousands of additions that are not drift. Exclude
`nixos-scepter/nixos/` and both `*_vault-manifest.sha256` files, exactly as step 1 did.

_Caveat on the test above: the `nixos-files/nixos/` case was exercised against a synthetic
row, because the real manifest has none. The rule is correct and costs nothing to keep (it
matters for the T7, whose vault copy is built by a different path) but it is not covered by
real data here._

## Part 7: the prose sweep

The README rule is that a record which no longer matches the repo is a bug, the same as a
stale comment. Counts as of 2026-09-15, this file excluded:

| literal | refs | heaviest files |
|---|---|---|
| `modules/hosts/nixos.nix` | 40 | README (4), across 20 subsystem records |
| `nixos-files` | 59 | `2026-09-03_root-reinstall.md` (24), `2026-09-04_t7-lock.md` (6), host file (4), the handoff notes (3) |
| `hardware/nixos.nix` | 24 | `2026-08-19_machine-rebuild.md` (4), README (2) |
| `nixos-logs` | 37 | `log-archive.nix` (7), `2026-08-25_log-retention-plan.md` (6), `suite.sh` (3) |
| `nixos#nixos` / `nixosConfigurations.nixos` | 17 | README (4), `2026-09-03_root-reinstall.md` (4), 2 skill files |
| `nixos-install-cache` | 10 | `2026-09-03_root-reinstall.md` |
| `nixos-claude` | 5 | `2026-09-03_root-reinstall.md` |

About 190 references. Re-grep before executing:

```sh
cd ~/nixos
for lit in "hosts/nixos\.nix" "hardware/nixos\.nix" "nixos-files" "nixos-logs" \
           "nixos-claude" "nixos-install-cache" "nixos#nixos\|nixosConfigurations\.nixos\b"; do
  echo "== $lit"; command grep -rn -- "$lit" --include="*.md" --include="*.nix" --include="*.sh" .
done
```

`--include` is quoted because the interactive shell is zsh, which expands a bare
`--include=*.md` itself and fails the whole command.

**Substitute paths, not sentences.** A path that no longer resolves is a bug, so every one
moves, historical narrative included. A sentence about what was true in August stays true;
only the path inside it changes.

**Four references need reading rather than substituting:**

- `2026-08-19_machine-rebuild.md:123`: "Same machine, new/wiped root disk: keep the hostname
  `nixos` and the host file." This record reverses that. Amend it in that file's established
  `_Amended <date>: <note>_` form, pointing here.
- `../nixos-operations/reference/2026-08-22_multi-host.md:16`: calls the host file "the
  template to copy from" for a second host. Nothing to add: earlier drafts of this plan asked
  for a sentence explaining the quoted attribute name, and `nixos-scepter` is a plain
  identifier that needs no explanation. **That instruction is withdrawn**: if it was already
  carried out, delete the sentence.
- `log-archive.nix:80`: the comment that says the directory is "Named `nixos-logs` for the
  HOST". It is now correct again under the new name; keep the sentence, change the name, and
  it goes on explaining why the directory is host-named at all.
- `../storage/2026-09-04_t7-lock.md:100-101`: the rsync and `git clone` that rebuild the T7
  reference `--exclude='/nixos-files/nixos/'` and `"$T7"/nixos-files/nixos`. These are
  commands, not description: stale paths here silently exclude nothing and clone to the wrong
  place on the next rebuild of that drive.

**The Mac's sweep is four lines and is already overdue**, because that machine was renamed
on 2026-09-16 while this one was not. `174-macbook-26` reads as current in
`../network/2026-09-03_tailnet-and-tailcat.md` at line 14 ("which is its name now": now
false), line 41 (the tailnet table, with the MagicDNS name) and line 52 (what resolves from
either end), and in `2026-08-19_machine-rebuild.md:225`, a command run on the Mac. All four
become `macos-lodestar`. **These do not depend on this rename and can go first.** The
`174-macbook-pro-2024` mentions in the colour-management, remote-desktop and backlog records
are history of a deleted node and stay as they are; line 41's own "was <old name> until 2026-09-15"
clause is history too and gains the 2026-09-16 rename rather than losing the old name.

**The recovery runbook goes first if the sweep is split.**
`2026-09-03_root-reinstall.md` holds 24 `nixos-files` references plus
`--flake /root/nixos#nixos` at line 226 (the disko destroy/format/mount step), line 765
(`nixos-install`) and line 742 (`destroyFormatMount`). A stale flake target in the step that
destroys and reformats the root disk, or a stale vault path in the step that fetches the
install source, is the worst place in the repo to leave one.

**The skill files are executed, not read.** `ai/claude/skills/dolphin-save/SKILL.md:110` and
`noctalia-location-set/SKILL.md:89,152` carry rebuild commands and a `git add` of the host
file. They are prose that is itself configuration, so a stale command in them runs.

**the handoff notes** describes where everything is and is the first file read after a long time
off. It carries 3 `nixos-files` and 2 `nixos-logs` references and gains the T7 open item.

## Execution order

Parts 1 and 2 are one commit: the repo must never be in a state where the hostname has moved
and `flakeHost` has not.

1. Confirm **D1** (the directory scheme). Everything downstream is shaped by it.
2. `git mv` both host files; edit the three lines (Part 1).
3. Fix H1–H3 (Part 2). H4 needs no edit, only Part 1's rename.
4. `nixos-rebuild build --flake ~/nixos#nixos-scepter`: build before switching, so a missed
   attribute is caught without touching the running system.
5. `sudo nixos-rebuild switch --flake ~/nixos#nixos-scepter`. Use the full command; the `nr`
   alias is one of the things being fixed.
6. Verify (below). Commit Parts 1–2.
7. Part 4 steps 1–2 (SSD, vault) with the option defaults and `syncTargets` in the same
   commit as the moves, so the config never points at a path that no longer exists.
8. Start `log-archive.timer` again (Part 4 step 1): after the rebuild, not before.
9. Part 5: rename the Syncthing device; re-run the state sweep to catch anything new.
10. Part 6: rewrite the manifest, verify the hash column, schedule the re-verify run.
11. Part 7: the doc sweep, recovery runbook first.
12. On the Mac (already named `macos-lodestar`): fix its SSH targets, Moonlight host and
    saved aliases, which point at `nixos.tail-example.ts.net` and could not be corrected
    before now. Read both names back from one `tailscale status` to close the tailnet out.
13. When the T7 is next connected: Part 4 step 3, then clear the the handoff notes item.

## Verification

```sh
hostnamectl | grep 'Static hostname'          # nixos-scepter
cat /etc/hosts                                # 127.0.0.2 nixos-scepter, regenerated
tailscale status --json | grep -E '"HostName"|"DNSName"' | head -2   # this box
tailscale status | grep -iE 'nixos-scepter|macos-lodestar'   # both, after the Mac moves
nixos-rebuild list-generations | head -2      # new label carries nixos-scepter
security-manager config get                   # H1: real host toggles, not module defaults
security-manager logs --list                  # Part 4: resolves to ~/nixos-scepter-logs
nix eval ~/nixos#nixosConfigurations.nixos-scepter.config.networking.hostName
command grep -o 'name="nixos"' ~/.local/state/syncthing/config.xml   # Part 5: must be empty
```

`security-manager config get` is the one that matters, because H1 is the failure that reports
success. Read its output against the toggles actually set in the host file; a column of
module defaults means `HOSTS_REL` was missed.

New generations label as `<stamp>_nixos-scepter-workstation-niri-26.11`
(`base/generations.nix:46`). That label is also the systemd-boot version field, which is what
disambiguates the menu entries. Every one is titled `NixOS`
(`../typography/2026-08-18_boot-menu-readability.md`), so the boot menu shows the new name
from the next generation on. The 30 existing generations keep `nixos` in their labels, which
is correct: they record what the machine was called when they were built.

## Rollback

The system side rolls back like any generation: pick the previous one at boot, or
`nixos-rebuild switch --rollback`. The repo side is a `git revert` of the Part 1–2 commit.
Tailscale follows the hostname back on the next daemon start with no admin-console work,
again because the node key never moved.

**Reverse the directories before the generation, never after.** Once Part 4 has run, every
older generation still carries the old `logArchive.dest` and the old `syncTargets`. Roll the
generation back on its own and you get a system configured for `~/nixos-logs` and
`/mnt/hdd-1/nixos-files/nixos` while the directories sit at the new names: the archive
silently creates a fresh old-named directory and writes there, and the rotation reports its
sync target missing and moves on. Both failures are quiet, which is the same shape as H1.
Inverse `mv`s first, then the generation.

Part 4 is reversible by those inverse `mv`s while only the SSD and vault have moved. Once the
T7 has been renamed too, rolling back means unlocking that vault again, so treat Part 4 step
3 as the point of no cheap return.

The prose sweep does not roll back cleanly, which is why it is a separate commit and goes
last.

## Follow-ups this implies

- **`flakeHost` defaulting to `"nixos"` is the bug behind H2.** It defaults to a value
  correct for one specific host, in a repo whose `mkHost` exists to support several.
  Defaulting it to `config.networking.hostName` would have made this rename inert there. Out
  of scope here; worth its own change.
- **`HOSTS_REL` should be derived, not written down.** Its comment already says it "becomes a
  config key the day a second host exists". This rename is the cheaper argument for the same
  fix, and H1's failure mode is the reason to make it.
- **A host-named path appears in three places with three separate copies of the default**
  (`log-archive.nix:70`, `suite.sh:925`, and the `syncTargets` literals in the host file).
  The comment at `log-archive.nix:80` manages this by telling the reader to change both; one
  option read by both would remove the need for the instruction.
- **If restic is ever re-enabled**, snapshots taken after the rename carry the new host in
  their `hostname` field, which `disk-manager.sh:962` reads per snapshot. The old B2 snapshots
  were deleted 2026-09-15, so there is no old-host set to reconcile and this costs nothing
  today: but a restore from any older medium would show two hostnames for one machine.
- **The T7 and the vault will disagree until Part 4 step 3 runs.** That is the one window in
  this plan where the two backup copies have different shapes, and the rotation's skip-and-
  report behaviour means it will not shout about it.
