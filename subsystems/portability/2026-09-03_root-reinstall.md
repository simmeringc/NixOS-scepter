# 2026-09-03_root-reinstall.md: wiping the root SSD and reinstalling from this flake

_Written 2026-09-03. The root SSD is wiped and NixOS is reinstalled from this repo with an
encrypted root, so nothing from the old home survives and the disk is encrypted at rest.
The Windows disk is untouched and stays the firmware default. The box stays usable.
Amend in place as the reinstall proceeds; the "Status" section is the record._

## What changes

| before (2026-08-05 install) | after |
|---|---|
| GPT: 1 GiB ESP + plain ext4 root, by uuid in a generated scan | GPT: 1 GiB ESP + one LUKS2 container, btrfs inside, three subvolumes (`@` `/`, `@nix`, `@home`), declared as a disko layout in `hardware/nixos.nix` |
| root readable by anyone with the disk | passphrase at boot (scripted initrd); TPM unlock and lanzaboote are the next staged steps, not this one |
| home full of app state, the age key, a signed-in shell | home empty; the age key comes back from Bitwarden by hand |
| swapfile on ext4 with a random key per boot | same swapfile module, now on btrfs (nixpkgs creates it with nocow); the random key stays |

The design is the one fixed in 2026-08 (`subsystems/storage/2026-08-08_backup-encryption-plan.md`,
"Encryption model", and `backlog/2026-08-19_staged-rollout.md` steps 3 and 5). One change
from that plan: no `nixos-anywhere`. The built system is 39.3 GiB and the installer runs
from 30 GiB of RAM, so the install cannot build or download the closure on the live USB.
Instead the system was built here, exported to the T7 as a binary cache, and is copied
straight into the new disk's store. No network is needed during the install.

## What the T7 carries for this

All under `T7 Shield/unencrypted/nixos-files/`:

| path | what |
|---|---|
| `nixos/` | this repo, fast-forwarded to the commit that shipped this runbook |
| `nixos-install-cache/` | a `file://` binary cache: the built system (3205 store paths, 39.3 GiB, 16 GiB compressed) and the two disko scripts; unsigned, so every `nix copy` from it needs `--no-check-sigs` |
| `nixos-claude/` | a copy of `~/.claude` without credentials (memory, transcripts, settings) |
| `nixos-logs/` | the log archive, also on the HDD |

The exact store paths are in two one-line files beside the cache, `SYSTEM` and `FORMAT`,
written after the final build. They are not written here because the system path embeds
the git revision it was built from (`system.configurationRevision`, base/generations.nix),
so a commit that named the path would change the path. `FORMAT` is stable:

```
/nix/store/j09l95xiq8hsb9177ahdwin165igni9l-disko-destroy-format-mount/bin/disko-destroy-format-mount
```

The format script names the disk by id, `nvme-WDC_WDS100T2B0C-00PXH0_SERIAL-REDACTED` (the WD
Blue 1 TB). The Windows disk is `nvme-T-FORCE_TM8FPZ002T_TPBF2503310120100275` and is never
mentioned in the layout. The script asks for confirmation before it touches anything unless
it is given `--yes-wipe-all-disks`.

## Gates, all of them before the wipe

- **G1. Bitwarden holds** the age key (`~/.config/sops/age/keys.txt` contents), the vault
  passphrase, and the vault's LUKS header `luks-header-hdd-1_2026-09-02_214421.img`
  (attached; the old 2026-08-17 header deleted). Then the header copy at the top of the
  T7's `unencrypted/` is deleted: Bitwarden only.
- **G2. Tailnet lock.** `tailscale lock status` here trusts two signing keys: this node's
  and `tlpub:a186ab17` (prefix). Confirm on the Mac that `tailscale lock status` shows that second
  key as its own. If it does not, the reinstalled node can never be signed: copy
  `/var/lib/tailscale/tailscaled.state` (root-owned; it holds the node key) into the vault
  before the wipe and restore it after, or disable tailnet lock first.
- **G3. Everything is pushed and the three checkouts agree** (`git status` clean here,
  same commit on `~/nixos`, `/mnt/hdd-1/nixos-files/nixos`, the T7's `nixos-files/nixos/`, and GitHub).
- **G4. Last sync of `~/.claude`** into `nixos-claude/` on the HDD and the T7, then
  `gh auth logout` and Claude Code `/logout`. From here the box has no credentials.
- **G5. Accepted losses.** The last 14 days of journal and audit logs on the SSD (the
  archive is off), Sunshine and Moonlight pairing, Steam installs, browser profiles, shell
  history, the `nixos-manager` generation subjects. Nothing else on the SSD is unique.
- **G6. The live USB boots.** Reboot, pick the USB (`nixos-graphical-26.05-x86_64`) from the
  firmware menu, see the desktop. Secure Boot is enabled in this firmware and systemd-boot
  runs under it today; if the USB is refused, disable Secure Boot for the install and
  re-enable it after the first boot of the new system.

## The install, from the live USB

Boot the USB. Open a terminal, `sudo -i`. Plug in the T7. It mounts through the file
manager, or by hand: find it with `lsblk -o NAME,LABEL,SIZE` (the `T7 Shield` label) and

```sh
mkdir -p /t7 && mount -o uid=1000,gid=100 /dev/disk/by-label/T7\\x20Shield /t7
```

Then, in order:

```sh
export NIX_CONFIG="experimental-features = nix-command flakes"
CACHE="file:///t7/unencrypted/nixos-files/nixos-install-cache"
SYSTEM=$(cat /t7/unencrypted/nixos-files/nixos-install-cache/SYSTEM)
FORMAT=$(cat /t7/unencrypted/nixos-files/nixos-install-cache/FORMAT)

# 1. the format script, into the installer's own store (458 MiB)
nix copy --from "$CACHE" --no-check-sigs "$(dirname "$(dirname "$FORMAT")")"

# 2. wipe, partition, encrypt, format, mount at /mnt. It shows the layout and asks to
#    confirm, then asks for the NEW root passphrase twice. Choose it now and put it in
#    Bitwarden as "nixos root LUKS passphrase" the moment it is typed.
"$FORMAT"

# 3. what it made: cryptroot open, btrfs subvolumes on /mnt, /mnt/nix, /mnt/home, ESP on /mnt/boot
lsblk /dev/disk/by-id/nvme-WDC_WDS100T2B0C-00PXH0_SERIAL-REDACTED && findmnt -R /mnt

# 4. the whole system, T7 -> the new disk's store (16 GiB read, 39 GiB written)
nix copy --from "$CACHE" --to "local?root=/mnt" --no-check-sigs "$SYSTEM"

# 5. make it the system profile and install systemd-boot into the ESP (writes the
#    "Linux Boot Manager" firmware entry and puts it first; fixed at first boot)
nixos-install --root /mnt --no-root-password --no-channel-copy --system "$SYSTEM"

# 6. the user's password. Not declared in the repo (users.mutableUsers is the default),
#    so without this the login screen accepts nothing.
nixos-enter --root /mnt -c 'passwd simmeringc'

# 7. done
umount -R /mnt && cryptsetup close cryptroot && reboot
```

Step 4 is the long one. Step 5 only links a profile and writes the bootloader; the age
key is not there, so sops prints a warning about secrets it cannot decrypt, which is
expected (they are created at the first switch after the key is restored).

## First boot

1. Firmware menu, Linux Boot Manager. The initrd asks for the root passphrase in plain
   text. Then the usual greeter.
2. `sudo efibootmgr` lists the entries; put Windows first again:
   `sudo efibootmgr -o <Windows Boot Manager>,<Linux Boot Manager>,<the rest>`.
3. Age key from Bitwarden into `~/.config/sops/age/keys.txt`, mode 600, the directory 700.
4. The repo: `cp -r "/run/media/simmeringc/T7 Shield/unencrypted/nixos-files/nixos" ~/nixos`, then
   `git -C ~/nixos remote set-url origin https://github.com/simmeringc/NixOS-scepter.git` once
   `gh auth login` has run (the T7 copy's remote already points at GitHub; the copy is
   only to avoid a clone over the network).
5. `sudo nixos-rebuild switch --flake ~/nixos#nixos`. This is the same closure as the
   installed generation plus the decrypted secrets; it should download nothing.
6. Checks: `lsblk` shows `cryptroot` under the WD Blue with `/`, `/nix`, `/home` on it;
   `sudo cryptsetup luksDump /dev/disk/by-partlabel/disk-root-luks` shows LUKS2 with one
   keyslot; `security-surface` and `confinement-verify` pass; the vault opens by hand
   (`systemctl restart systemd-cryptsetup@hdd1 && sudo mount /mnt/hdd-1`).
7. `sudo tailscale up`, then sign the node from the Mac (G2). Pair Moonlight again if the
   remote desktop is wanted (`subsystems/remote-desktop/2026-08-17_pairing-runbook.md`).
8. Claude memory, if wanted: copy only `nixos-claude/projects/` into `~/.claude/projects/`.
   Home Manager owns `CLAUDE.md`, `commands`, `scripts` and `skills/*` as symlinks, so the
   rest of the copy must not be written over them.

## If it goes wrong

There is nothing to roll back to on the SSD once step 2 has run, and nothing that needs
rolling back: Windows boots from its own disk, every input to the install is on the T7, and
the steps are idempotent from step 2 onward. Start again from the USB. If the built system
will not boot at all, the fallback is the T7 checkout plus network: boot the USB, run the
format script, then `nixos-install --flake /t7/unencrypted/nixos-files/nixos#nixos --root /mnt`, which
builds into the new disk's store (`--store /mnt`) and downloads from cache.nixos.org, slow
but not RAM-bound.

## After this

The staged rollout continues from step 5 (`backlog/2026-08-19_staged-rollout.md`): systemd
initrd plus TPM2 unlock so the passphrase is not typed at every boot, then lanzaboote for a
signed boot chain, each verified by a reboot. Impermanence last. `hardware/nixos.nix` is
where the layout lives now; the old by-uuid scan is gone with the disk it described.

## Status

- 2026-09-03 04:36: disko added to the flake (input `disko`, module in `mkHost`), the layout
  written, the system built without switching (the running system is still the ext4
  install and must not switch to this layout before the reinstall: its generation would
  point at a `cryptroot` that does not exist). Dry run of the format script read; closure
  exported to the T7, then rebuilt from the clean commit and the delta exported, `SYSTEM`
  and `FORMAT` written. Gates G1 to G6 open.
