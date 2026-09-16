# 2026-08-19_machine-rebuild.md: the machine from bare metal

_Snapshot: 2026-08-19. Status: **RUNBOOK, never exercised end to end.** Every step is
derived from modules and records that are live, and the one step that matters most (a
full restore into an empty `/home`) has only been rehearsed as a 2-file test
(`subsystems/storage/2026-08-17_first-backup-log.md`). Step 3 of
`backlog/2026-08-19_staged-rollout.md` (disko + `nixos-anywhere`) is the planned full
rehearsal; it will replace phase R2 below and this document is edited in place when it
lands. The `hdd1` restore test is still owed (vault M4 upload in flight since
2026-08-18)._

_Amended 2026-09-04: the `hdd1` restore test passed 2026-08-22
(`subsystems/storage/2026-08-22_restore-test.md`). R2 is superseded by the 2026-09-03 root
reinstall (`2026-09-03_root-reinstall.md`), which was a partial rehearsal of this runbook:
wipe, encrypt, install and rebuild ran; the restore into an empty `/home` (R4) did not, and
has still never been rehearsed. Restic is off by decision since 2026-09-02, so R3 and R4
now start by turning it on (one host line) or running restic by hand with the sops values.
R1's advice about `hardware/nixos-scepter.nix` is inverted below: the file now carries the root
layout and must be kept._

## Scope

Portability's other record costs the road away from NixOS; this one is portability in
the plainer sense: the *hardware* is replaceable. It brings the machine back after
losing it: a dead root disk, a dead computer, a stolen computer, or the deliberate
Phase 3 wipe-and-reinstall. The premise is the backup plan's goal sentence: the machine
is disposable, because everything that matters lives in the git repo (the system) and in
two restic repositories on B2 (the data).

Not covered here: restoring one file (Disk Manager's snapshot browser over
`restic mount`), and bringing a *session* back across an ordinary reboot
(`subsystems/recovery/`).

## The dependency chain

Everything recoverable hangs from one memorized secret. The chain, in the order a
rebuild walks it:

```
Bitwarden master password (memorized)
  └─ Bitwarden vault
       ├─ GitHub account  ──────────► this repo (the system, incl. secrets/ ciphertext)
       ├─ age key  ───────────────► decrypts secrets/secrets.yaml at activation
       │                              ├─ restic repo password
       │                              ├─ B2 key for simmeringc-ssd1
       │                              ├─ B2 key for simmeringc-hdd1
       │                              └─ vault LUKS keyfile (slot 1)
       ├─ Backblaze account  ─────► can re-mint B2 keys if the sops copies are lost
       └─ vault LUKS passphrase  ─► opens the WD Blue on any machine (slot 0)
```

The printed sheet (claimed by the backup plan: age key + restic password, "somewhere
physical") is the Bitwarden-less fallback. The age key is deliberately standalone, not
derived from the SSH host key, precisely so that a reinstall that replaces host keys
cannot invalidate the secrets that guard the backups.

**Minimal survival sets.** What must survive the disaster for recovery to complete:

| Surviving | Recoverable? | Path |
|---|---|---|
| Bitwarden + GitHub | everything | the normal runbook below |
| printed sheet + GitHub | everything | sheet supplies age key; repo supplies ciphertext |
| Bitwarden only (GitHub gone) | everything | Backblaze login mints new B2 keys; restic password opens `ssd1`; the restored `/home` contains `~/nixos`, a full working tree with history |
| printed sheet only | **nothing** | the sheet has no B2 credential and no ciphertext to decrypt |

That last row is a real hole: the sheet should also carry the two B2 application keys
(or the Backblaze login). Listed under gaps.

## What comes back, what is re-done, what is gone

The everyday answer first, because it is the reason this repo exists: **every program
and every setting comes back, and none of it is reinstalled or reconfigured by hand.**
The day-to-day machine returns from two places, and knowing which is which is most of
understanding the runbook:

| Layer | Where it lives | Comes back at |
|---|---|---|
| every installed program, desktop to CLI | the repo: the host file flips the options | the R3 rebuild |
| every declared setting: niri, keybinds, bar, theme, fonts, gamut clamp, git, zsh, ghostty | the repo: the feature modules | the R3 rebuild |
| state apps manage themselves: browser profiles and logins, notes, projects, shell history, Steam installs, editor state | the `ssd1` repo: all of `/home`, hourly | the R4 restore |
| the media library | the `hdd1` repo: append-only | R5 |

The split is the README's application-config convention: config the repo declares is
rebuilt from the modules; state an app owns lives in `/home` and rides the backup. And
the rebuild is not "reinstall the latest of everything": `flake.lock` is committed, so
R3 reproduces the exact program versions the machine ran as of its last push.

**Restored by the `ssd1` repo:** all of `/home/simmeringc` (this repo's working tree,
dotfiles, projects, Steam installs, speech models, browser profiles, `~/.claude`, the
vault's LUKS header backup image) plus `/srv/immich` with its nightly Postgres dumps.

**Re-done by hand, because it is machine identity and a rebuilt machine is a new
machine:**

| What | Why | Where the procedure is |
|---|---|---|
| Tailscale login + tailnet-lock signature | new node key; the tailnet is locked, so an existing signing node must sign it | phase R6 below |
| Syncthing pairing with the phone | device IDs are per-device by design | `network/syncthing.nix` |
| Sunshine / Moonlight pairing | pairing is per-install | `subsystems/remote-desktop/2026-08-17_pairing-runbook.md` |
| User password (`passwd`) | users are mutable; no hash in the repo | phase R3 |
| `virsh net-start default` once | libvirt first-run step | `virtualization/libvirt.nix` |

**Gone by design:** clipboard history (`~/.cache/cliphist` is the one secrecy exclusion
in the `ssd1` job; it is regenerable and must never be uploaded).

**Fragile:** the GNOME keyring (which holds the `gh` auth token, among others) is
encrypted with the login password. Restore it and then set a *different* login password
and it will not open. Either keep the same password or expect to re-run `gh auth login`
and re-enter whatever else lived in the keyring.

## The runbook

Phases are ordered by dependency: credentials before repo, repo before rebuild, rebuild
before restore, restore before re-pairing.

### R0. Credentials in hand

From the phone or any other machine: unlock Bitwarden. Have ready the GitHub login, the
age key, and (for the vault disk, if it needs reformatting) the LUKS passphrase.

### R1. Triage the hardware fork

- **Same machine, new/wiped root disk:** keep the hostname and the host file. _Amended
  2026-09-16: this read "keep the hostname `nixos`"; the host was renamed `nixos-scepter`
  that day (`2026-09-15_hostname-change.md`), which is the identity-change case this record
  set aside. The advice stands as a rule: a reinstall keeps whatever the hostname is._
  **Keep `hardware/nixos-scepter.nix`.** _Amended 2026-09-04, inverting the earlier advice here
  ("delete it before the first rebuild", written when the file was a plain by-uuid scan
  of the old disk). Since 2026-09-03 its bottom half is the authored disko layout of the
  LUKS2 root, which names the disk by id and needs no UUIDs; `nix-init.sh` regenerates
  only a plain scan when the file is missing, so deleting it loses the root layout. If the
  board changed, refresh only the top half from `nixos-generate-config
  --show-hardware-config`. Deleting the file is now the single easiest way to fail the
  runbook._
- **New machine:** copy `modules/hosts/_template.nix.example` to
  `modules/hosts/<hostname>.nix` and port the `my.*` toggles that still apply from
  `nixos.nix`. The ones that are hardware-bound and must be re-checked rather than
  copied: `my.hardware.nvidia.enable`, `my.security.hiddenDisks` (that serial is the old
  machine's Windows disk), the mouse-DPI table, and both `mediaVault` UUIDs (only valid
  if the physical WD Blue moves over).

### R2. Install a minimal NixOS

_Superseded 2026-09-03: disko landed and the layout is in `hardware/nixos-scepter.nix`. The
install is now the procedure in `2026-09-03_root-reinstall.md` (the disko format script,
then `nixos-install --flake` from the live USB; `nixos-anywhere` was dropped because it
needs a second machine and the USB can run both commands itself). What follows is the
pre-disko text._

Until staged-rollout step 3 lands there is no declarative partitioning: boot the NixOS
ISO, partition by hand to match today's shape (ESP + ext4 root, no root LUKS yet),
install, boot, log in as `simmeringc`. Once disko + `nixos-anywhere` land, this whole
phase becomes one command from another machine, and this section gets rewritten.

### R3. Repo, key, rebuild

```sh
nix-shell -p git gh                       # neither is on a minimal install
gh auth login                             # GitHub credentials from Bitwarden
git clone https://github.com/simmeringc/NixOS-scepter ~/nixos

mkdir -p ~/.config/sops/age
# paste the age key from Bitwarden into keys.txt: BEFORE the first rebuild;
# sops.nix sets age.generateKey = false, so nothing will mint a substitute
chmod 600 ~/.config/sops/age/keys.txt

# same-machine reinstall: keep hardware/nixos-scepter.nix (see R1); it holds the root layout

bash ~/nixos/nix-init.sh                  # scan + git add + nixos-rebuild switch
passwd                                    # same password as before if the keyring matters
```

After the switch, confirm the secrets backbone before going further:
`sudo ls /run/secrets/restic` should list `password`, `b2-env-ssd1`, `b2-env-hdd1`.

_Amended 2026-09-04: with restic off by decision (`my.services.restic.enable = false`
since 2026-09-02) that directory and the `restic-backups-*` timers in R4 do not exist.
Flip the host line and switch first, or run restic by hand with the sops values._

### R4. Restore the NVMe's data

Do this from a TTY (Ctrl+Alt+F2), not from inside the desktop: the restore overwrites
the dotfiles of any running session. Stop the backup timers first so a half-restored
home is not snapshotted mid-flight.

```sh
sudo systemctl stop restic-backups-ssd1.timer restic-backups-hdd1.timer

# prove the repo and credentials before writing anything
sudo sh -c 'set -a; . /run/secrets/restic/b2-env-ssd1; set +a
  restic -r s3:s3.us-west-001.backblazeb2.com/simmeringc-ssd1 \
    --password-file /run/secrets/restic/password snapshots | tail'

# the restore; snapshot paths are absolute, so --target / puts everything back in place
sudo sh -c 'set -a; . /run/secrets/restic/b2-env-ssd1; set +a
  restic -r s3:s3.us-west-001.backblazeb2.com/simmeringc-ssd1 \
    --password-file /run/secrets/restic/password \
    restore latest --target /'

# Home Manager's symlinks now point at store paths from the OLD machine; one more
# switch relinks them against this machine's store
sudo nixos-rebuild switch --flake ~/nixos#nixos-scepter
sudo systemctl start restic-backups-ssd1.timer restic-backups-hdd1.timer
```

Ownership survives numerically (first user is uid 1000 on both installs); if `ls -ln
/home/simmeringc` says otherwise, chown once and note why here.

### R5. The vault

- **Disk survived (machine died around it):** nothing to do. The crypttab entry unlocks
  slot 1 with the sops keyfile on first access; UUIDs and host file are unchanged.
  `ls /mnt/hdd-1` is the whole verification. _Amended 2026-09-04: by hand, since
  `mediaVault.automount = false` (2026-09-02): `sudo systemctl restart
  systemd-cryptsetup@hdd1 && sudo mount /mnt/hdd-1`, then the `ls`._
- **Disk died:** redo M1 of `subsystems/storage/2026-08-16_media-vault-plan.md` by hand
  on the replacement; `cryptsetup luksFormat` (the Bitwarden passphrase becomes slot 0),
  `cryptsetup luksAddKey` with `/run/secrets/vault/keyfile` (slot 1), `mkfs.btrfs -L
  hdd-1`, create subvolume `@hdd1`. Then update `luksUuid` and `fsUuid` in the host
  file, take a fresh header backup and update `diskManager.luksHeaderBackup` to its
  dated name, rebuild, and restore the library the same way as R4 but from
  `b2-env-hdd1` / `simmeringc-hdd1` (snapshot paths are under `/mnt/hdd-1`, so
  `--target /` again). That repo is append-only and never pruned; expect every version
  of everything.

### R6. Rejoin the world

- **Tailnet:** `sudo tailscale up`, then on the MacBook (`macos-lodestar`, the
  other signing node): `tailscale lock sign nodekey:<hex>`; the pending key shows in
  `tailscale lock status` on either end. Delete the dead machine's node in the admin
  console. Both nodes hold signing keys, so either can bless the other's successor; if
  *both* are ever lost at once, recovery is the disablement secret, whose existence is
  unverified (gaps).
- **Syncthing:** re-pair with the phone in the Web UI (device ID is new).
- **Sunshine:** re-pair Moonlight per the pairing runbook (its known mislabelled field
  is documented there).
- **Immich:** `/srv/immich` came back in R4 including `backups/`; if the database does
  not start clean, restore the newest dump per Immich's documented procedure before
  first login.

### R7. Verify

The rebuild is done when: `restic snapshots` shows the pre-disaster history *plus* a
fresh post-restore snapshot; `/run/secrets` is populated; `ls /mnt/hdd-1` unlocks and
lists the library; the MacBook reaches the new node over the tailnet; and a desktop
login comes up with the restored dotfiles (Noctalia scheme, shell history, editor
state).

## If it was stolen, not dead

Rebuild is the same; what is different is that **until Phase 3 encrypts the root disk,
a stolen machine is a full compromise**, and the response happens from another device
*before* the rebuild starts. The NVMe holds, in the clear: the age key (hence all of
`secrets.yaml`), both B2 application keys, the restic repo password, the vault keyfile,
the `gh` token's keyring, live browser sessions, and the cliphist database; which is
the plaintext of everything ever copied, including at least one paste of the old B2
master key.

_Amended 2026-09-04: Phase 3 landed 2026-09-03. The root is LUKS2, opened by the TPM under
Secure Boot (`subsystems/security/boot/2026-09-04_secure-boot-chain.md`), so a machine
stolen powered off holds ciphertext; one stolen running, or with the passphrase, is still
the list above. The response order below is unchanged._

In order:

1. **Tailscale admin console: delete the stolen node.** It carries a *signed* tailnet
   member key; deletion is what revokes it. Tailnet lock stops new nodes, not stolen
   ones.
2. **GitHub:** revoke the `gh` token, rotate the password, sign out all sessions. The
   thief had push access to this repo.
3. **Backblaze:** rotate the master key and both application keys. The delete-less
   scoped keys mean the thief cannot destroy the repos, but they read them freely: and
   they hold the restic password too, so treat the *contents* of both repos as read.
4. **restic:** with new B2 keys minted, rotate the repo password (`restic key add`,
   then `restic key remove` on the old one) in both repos, and update `secrets.yaml`.
5. **age:** generate a new key, update `.sops.yaml`, `sops updatekeys
   secrets/secrets.yaml`, commit. The old key read every secret above, which is why it
   rotates last-but-not-least rather than not-at-all.
6. **Browser-session accounts** (Google first): sign out all sessions, rotate anything
   cliphist plausibly held. The deferred key-rotation rehearsal (the first-backup log's
   "still owed" list, item 3) exists because this list was already known to be dirty.

This ordering is the theft half of the rehearsal the key-rotation exercise deferred; if
the exercise happens first, steps 3-5 become a re-run of something already practiced.

## Gaps, in priority order

1. **Never rehearsed.** Staged-rollout step 3 is the rehearsal; until a wipe-and-rebuild
   has been done once, this document is a derivation, not a record of something that
   worked. _2026-09-04: partly rehearsed by the 2026-09-03 reinstall (wipe, encrypt,
   install, rebuild to HEAD); the `/home` restore was not._
2. **The printed sheet cannot recover alone** (no B2 credential on it): add the two
   application keys or the Backblaze login to it, and while at it verify the sheet
   actually exists and carries what the backup plan claims.
3. **Unverified Bitwarden contents:** the age key entry has never been audited against
   the live file, and the restic password was still owed to Bitwarden as of the
   first-backup log. Verify both; a wrong copy discovered on rebuild day is the same as
   no copy. _2026-09-04: `rotate-keys` filed every value in Bitwarden on 2026-09-02 and
   again 2026-09-03 (`subsystems/security/key-rotation/`); the age key on this box was
   restored from that entry after the reinstall, which is the audit._
4. **Tailnet-lock disablement secret:** never confirmed saved. If both signing nodes are
   lost together, the tailnet is unrecoverable without it.
5. **Bitwarden 2FA recovery codes:** the whole chain hangs from Bitwarden; confirm its
   2FA recovery path exists outside any machine on this desk.
6. **`hdd1` restore untested** until vault M4 lands and its test-restore passes.
   _2026-09-04: passed 2026-08-22._
