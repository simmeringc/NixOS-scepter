# 2026-09-15_hostname-change.md: renaming this machine to `nixos-scepter`

_Written 2026-09-15. Status: **EXECUTED 2026-09-16.** The machine is `nixos-scepter` from
generation 32 (`2026-09-16_11h41m17s-nixos-scepter-workstation-niri-26.11`, revision
`b8403fc`). Every count and file:line below was read on the day of writing; the execution
notes at the end record where reality differed._

_Scope is the host identity and everything that names it: the host declaration, the code
that hardcodes the old name, the network identity, the state that copied the hostname once,
and the prose. **Not the on-disk directories**: `nixos-files/` and `nixos-logs/` are named
for the distribution and the repo, not for this box, and they stay (Part 4, dropped)._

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

_**Amended 2026-09-16, second time: Parts 4 and 6 are dropped and the rename is being
executed.** The directory half rested on reading `nixos-files/` and `~/nixos-logs` as
host-named state. They are not host-named: `nixos` there is the distribution and the repo
(the vault folder holds the NixOS configuration, its install cache and a NixOS system's
journals) so a box called `nixos-scepter` running NixOS keeps both paths unchanged. Part 6
went with it, having existed only to repair paths Part 4 would have moved. What that removes
is listed under Part 4; the short version is that no drive needs to be connected, no manifest
is rewritten, `syncTargets` does not move, and the rollback loses its one ordering hazard._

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
`nixos-scepter.tail-example.ts.net`: **but only at a daemon start, and the switch does not
cause one.** Verified 2026-09-16 by diffing `tailscaled.service` between the running and the
built generation: byte-identical, so activation leaves the daemon running with the old name.
After the switch: `sudo systemctl restart tailscaled`, then read it back. The exception is a name set by hand in the admin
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

## Part 4: the on-disk directories (DROPPED 2026-09-16)

**Nothing on disk moves.** The earlier drafts treated `~/nixos-logs` and
`/mnt/hdd-1/nixos-files/` as host-named state that had to follow the machine. They are not.
`nixos` in those paths is the distribution and the repo, not this box: the vault folder holds
the NixOS configuration, its install cache and this machine's `~/.claude`, and the log archive
holds a NixOS system's journals. Renaming the host does not make any of that untrue.

The table is kept because it is the evidence the decision turns on. Two rows are reclassified
from the earlier drafts and marked:

| path | named for | rename |
|---|---|---|
| `~/nixos-logs` | the **OS**: reclassified; `log-archive.nix:80` calls it host-named and that comment is now wrong (Part 7) | **no** |
| `/mnt/hdd-1/nixos-files/` | the NixOS config, its install cache and its logs: reclassified | **no** |
| `<drive>/nixos-files/nixos/` | the **repo** (`~/nixos`), a git checkout | no |
| `<drive>/nixos-files/drive-boot-keys/` | this machine's disks, not the host name | no |
| `/var/lib/nixos` | stock NixOS state (uid/gid maps): the **OS** | no |
| `/var/lib/nixos-manager` | the **app** `nixos-manager` | no |
| B2 buckets `simmeringc-ssd1` / `simmeringc-hdd1` | the user and the **disk** | no (and both are deleted) |

**D1 and A1 are moot** and the decision they gated is closed. What the drop removes from the
rest of this plan, all of it downstream of the one decision:

- `my.security.keyRotation.syncTargets` keeps pointing at `/mnt/hdd-1/nixos-files/nixos`. That
  was the highest-consequence path in the plan (a stale entry there is reported and skipped,
  leaving a drive holding a `secrets.yaml` only the retired age key can open) and it is now
  not touched at all.
- The `log-archive.nix:70` and `suite.sh:925` default pair keeps its shared value, so the
  warning about changing the two together does not apply to this rename.
- Part 6's manifest rewrite has nothing to rewrite (dropped below).
- **Neither drive has to be connected.** The T7 was the plan's one open-ended item; it is not
  part of this rename, so nothing is left pending on a drive that lives on the Mac.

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

## Part 6: the vault manifest (DROPPED 2026-09-16)

No path on the drive changes (Part 4), so nothing in
`/mnt/hdd-1/nixos-files/2026-09-04_vault-manifest.sha256` needs rewriting and the overnight
re-verify run it would have required is not owed. The 316,295 lines stand as the record of
2026-09-04 that they are.

Worth keeping for the next time a vault directory really does move, because all of it was
verified rather than assumed: a manifest is a hash column and a path column, so a directory
rename is a 57 MB text rewrite and not the 1.58 TB re-hash an earlier estimate claimed; write
a new dated file beside the old rather than editing a dated record in place; order `sed` rules
most-specific-first or the general rule eats the specific ones; prove the rewrite by comparing
the sorted hash column, which must come out byte-identical; and re-verify with the same
exclusions the original run used, or the diff reads as thousands of false differences.

## Part 7: the prose sweep

The README rule is that a record which no longer matches the repo is a bug, the same as a
stale comment. Three literals, not seven: the path literals went with Part 4, and
`nixos-files`, `nixos-logs`, `nixos-claude` and `nixos-install-cache` are **not swept**;
every one of them is still correct. Counts re-grepped 2026-09-16, this file excluded:

| literal | refs | heaviest files |
|---|---|---|
| `modules/hosts/nixos.nix` | 40 | README, across 20 subsystem records |
| `hardware/nixos.nix` | 24 | `2026-08-19_machine-rebuild.md` (4), README (2) |
| `nixos#nixos` / `nixosConfigurations.nixos` | 17 | README, `2026-09-03_root-reinstall.md`, 2 skill files |

81 references across 37 files, against about 190 when the directories were in scope. Re-grep
before executing:

```sh
cd ~/nixos
for lit in "hosts/nixos\.nix" "hardware/nixos\.nix" "nixos#nixos\|nixosConfigurations\.nixos\b"; do
  echo "== $lit"; command grep -rn -- "$lit" --include="*.md" --include="*.nix" --include="*.sh" .
done
```

`--include` is quoted because the interactive shell is zsh, which expands a bare
`--include=*.md` itself and fails the whole command.

**Substitute paths, not sentences.** A path that no longer resolves is a bug, so every one
moves, historical narrative included. A sentence about what was true in August stays true;
only the path inside it changes.

**Three references need reading rather than substituting:**

- `2026-08-19_machine-rebuild.md:123`: "Same machine, new/wiped root disk: keep the hostname
  `nixos` and the host file." This record reverses that. Amend it in that file's established
  `_Amended <date>: <note>_` form, pointing here.
- `../nixos-operations/reference/2026-08-22_multi-host.md:16`: calls the host file "the
  template to copy from" for a second host. Nothing to add: earlier drafts of this plan asked
  for a sentence explaining the quoted attribute name, and `nixos-scepter` is a plain
  identifier that needs no explanation. **That instruction is withdrawn**: if it was already
  carried out, delete the sentence.
- `log-archive.nix:80`: the comment that says the directory is "Named `nixos-logs` for the
  HOST". **That is the one comment this rename makes false.** The directory does not move
  (Part 4), so the fix is to correct the claim rather than the name: it is named for the
  distribution and the repo, like `nixos-files/` beside it, and the host is `nixos-scepter`.
  The rest of that paragraph, telling the reader to keep `log-archive.nix:70` and
  `suite.sh:925` in step, is still true and unaffected.

**The Mac's sweep is four lines and is already overdue**, because that machine was renamed
on 2026-09-16 while this one was not. `174-macbook-26` reads as current in
`../network/2026-09-03_tailnet-and-tailcat.md` at line 14 ("which is its name now": now
false), line 41 (the tailnet table, with the MagicDNS name) and line 52 (what resolves from
either end), and in `2026-08-19_machine-rebuild.md:225`, a command run on the Mac. All four
become `macos-lodestar`. **These do not depend on this rename and can go first.** The
`174-macbook-pro-2024` mentions in the colour-management, remote-desktop and backlog records
are history of a deleted node and stay as they are; line 41's own "was <old name> until 2026-09-15"
clause is history too and gains the 2026-09-16 rename rather than losing the old name.

**The recovery runbook goes first if the sweep is split.** `2026-09-03_root-reinstall.md`
carries `--flake /root/nixos#nixos` at line 226 (the disko destroy/format/mount step), line
742 (`destroyFormatMount`) and line 765 (`nixos-install`). A stale flake target in the step
that destroys and reformats the root disk is the worst place in the repo to leave one. Its
`nixos-files` paths are correct as they stand and are not touched.

**The skill files are executed, not read.** `ai/claude/skills/dolphin-save/SKILL.md:110` and
`noctalia-location-set/SKILL.md:89,152` carry rebuild commands and a `git add` of the host
file. They are prose that is itself configuration, so a stale command in them runs.

**the handoff notes** describes where everything is and is the first file read after a long time
off. Its `nixos-files` and `nixos-logs` paths stay; what it needs is the new host name
wherever it names the machine, and **no** T7 item: nothing is left pending on that drive.

## Execution order

Parts 1 and 2 are one commit: the repo must never be in a state where the hostname has moved
and `flakeHost` has not.

1. `git mv` both host files; edit the three lines (Part 1).
2. Fix H1–H3 (Part 2). H4 needs no edit, only Part 1's rename.
3. Commit both together; an uncommitted rename is invisible to the flake (Part 1).
4. `nixos-rebuild build --flake ~/nixos#nixos-scepter`: build before switching, so a missed
   attribute is caught without touching the running system.
5. `sudo nixos-rebuild switch --flake ~/nixos#nixos-scepter`. Use the full command; the `nr`
   alias is one of the things being fixed.
6. Verify (below), including Part 3's Tailscale readback.
7. Part 5: rename the Syncthing device; re-run the state sweep to catch anything new.
8. Part 7: the doc sweep, recovery runbook first. Its own commit, and it does not roll back
   cleanly.
9. On the Mac (already named `macos-lodestar`): fix its SSH targets, Moonlight host and saved
   aliases, which point at `nixos.tail-example.ts.net` and could not be corrected before now.
   Read both names back from one `tailscale status` to close the tailnet out.

No step needs a drive connected, and nothing is left pending.

## Verification

```sh
hostnamectl | grep 'Static hostname'          # nixos-scepter
cat /etc/hosts                                # 127.0.0.2 nixos-scepter, regenerated
sudo systemctl restart tailscaled                                     # the switch does not
tailscale status --json | grep -E '"HostName"|"DNSName"' | head -2   # this box
tailscale status | grep -iE 'nixos-scepter|macos-lodestar'   # both, after the Mac moves
nixos-rebuild list-generations | head -2      # new label carries nixos-scepter
security-manager config get                   # H1: real host toggles, not module defaults
security-manager logs --list                  # still ~/nixos-logs: Part 4 is dropped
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

**With Parts 4 and 6 dropped, rollback is only those two moves and has no ordering hazard.**
The earlier plan had one: directories renamed under generations that still pointed at the old
paths, where the archive would quietly recreate an old-named directory and the rotation would
report its sync target missing and move on. Nothing on disk moves now, so that whole failure
mode is out of the plan rather than merely sequenced around.

The prose sweep does not roll back cleanly, which is why it is a separate commit and goes
last.

## Follow-ups this implies

- **`flakeHost` defaulting to `"nixos"` was the bug behind H2, and this rename fixes it
  properly** rather than moving the hardcode: the default becomes
  `config.networking.hostName`, so the option follows the host and the next rename is inert
  there. Done as part of Part 2, because substituting one host's name for another's would
  have left the same trap armed.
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
- **The two drives stay identical**, because nothing on them moves. That was the plan's one
  open-ended window and Part 4's drop closes it.
- **`~/nixos-logs` and `nixos-files/` now outlive a host rename**, which is the point of
  their names but was not written down anywhere until this plan had to decide it. The place
  it belongs is the `log-archive.nix:80` comment, which Part 7 corrects.

## Execution notes, 2026-09-16

What differed from the plan, in the order it was hit:

- **H3 fired first, as predicted.** The running shell still carried the old `nr` alias and
  `nixos-rebuild` refused `nixosConfigurations."nixos"`. Loud, harmless, fixed by using the
  full command; new shells have the corrected alias.
- **H2 was overstated.** `updates.enable = true` but `updates.autoPull = false` on this host,
  so there is no `security-manager` timer here; a stale `flakeHost` would have failed a
  *manual* `pull`, in front of someone. The fix (`default = config.networking.hostName`) is
  right regardless. A second copy of the same hardcode, `: "${HOST:=nixos}"` in
  `update-pipeline.sh`, the shell-side fallback for a `config.json` without `flakeHost`, was
  found in review and now falls back to `$(uname -n)`.
- **R1, the tailscaled restart, was real** (Part 3 above): after the switch `tailscale
  status` still reported `nixos` from a daemon started the previous evening.
- **Part 5:** Syncthing renamed with the user service stopped (`config.xml` line 2, the
  self device), restarted clean. The bounded state sweep found only the Sunshine web
  username (left, a credential) and Syncthing's own `config.xml.v0` migration backup
  (left). The sweep as written walks the Cryptomator FUSE mount under `~/.local/share` and
  times out when the T7 is unlocked; exclude `Cryptomator` and `Steam`.
- **A class the plan missed: presets that record the capturing host.** `wslayout` writes
  `"host": "<uname -n>"` into every saved preset and prints a "captured on nixos, not
  nixos-scepter" note on apply. Warn-only. The repo's `presets/demo-layout.json` is updated;
  presets in `~/.local/state/wslayout` re-record on their next save.
- **MagicDNS names in prose and one Mac-side script.** `nixos.tail-example.ts.net` sat in the
  tailnet record's table, the client-microphone record, and `2026-08-25_mac-mic-send.sh`'s
  `MIC_HOST` default: the last one is executed on the Mac and would have pointed at a name
  that no longer resolves. All moved, history noted in place.
- **The sweep landed at 73 substitutions plus hand edits**, not 81: the difference is this
  file, whose "old, new" rows keep the old names by design. The only literals left are
  inside `subsystems/security/outputs/`, raw audit captures that record what ran on a date.
- **Drives, though not part of the rename:** both `nixos-files/nixos` checkouts were behind
  and behind *each other* (HDD 15, T7 16 commits); fast-forwarded with rotate-keys' own
  fetch + `--ff-only` method. The 2026-09-15 root LUKS header that the secure-boot record
  listed as "stale on the T7" was copied across while the drive was up.
