# 2026-09-03_root-reinstall.md: wiping the root SSD and reinstalling from this flake

_Written 2026-09-03. The root SSD is wiped and NixOS is reinstalled from this repo with an
encrypted root, so nothing from the old home survives and the disk is encrypted at rest.
The Windows disk is untouched and stays the firmware default. The box stays usable.
Written to be followed alone, from a printout or the Mac, with no assistant on this
machine. Amend in place as the reinstall proceeds; the "Status" section is the record._

## What this does, in one paragraph

This machine boots from a 1 TB NVMe SSD (a WD Blue SN550; not the 4 TB WD Blue hard disk,
which is the vault and is never touched). That SSD is wiped, given an encrypted container,
and NixOS is installed into it from this repo. Every program and setting comes back,
because the repo describes all of it. Your home directory starts empty. Windows, on its
own disk, never notices. Afterwards the machine asks for a passphrase at every boot.

| before (2026-08-05 install) | after |
|---|---|
| plain, unencrypted root filesystem | LUKS2 container, btrfs inside, three subvolumes (`@` `/`, `@nix`, `@home`), declared in `hardware/nixos.nix` |
| root readable by anyone with the disk | passphrase at boot; TPM unlock and lanzaboote are the next staged steps, not this one |
| home full of app state, the age key, a signed-in shell | home empty; the age key comes back from Bitwarden by hand |
| swapfile with a random key per boot | same, on btrfs (nixpkgs creates it with nocow) |

The design is the one fixed in 2026-08 (`subsystems/storage/2026-08-08_backup-encryption-plan.md`,
"Encryption model", and `backlog/2026-08-19_staged-rollout.md` steps 3 and 5). One change
from that plan: no `nixos-anywhere`, which installs over SSH from a second machine; the
live USB can run the two commands itself.

## Part 1. Before you shut this machine down

Everything below must be true. Check each one.

- [ ] **Both backups ran** (the final run of 2026-09-02/03; the log is at
      `nixos-files/nixos-logs/2026-09-02_final-parking-run.log` on the HDD).
- [ ] **The keys were rolled** (`rotate-keys`, the full run) and every value from the
      `~/rotation-*.txt` file is in Bitwarden. Then that file was shredded.
- [ ] **Bitwarden has**: the age key (the whole `keys.txt`), the vault passphrase, the vault
      header `luks-header-hdd-1_<stamp>.img` as an attachment, the restic password, the B2
      key ids. The old 2026-08-17 header attachment is deleted.
- [ ] **The header copy on the T7 is deleted** (it sits at the top of `unencrypted/`).
      Bitwarden only.
- [ ] **On the Mac**, `tailscale lock status` shows its own key as `tlpub:a186ab17` (prefix), the
      second trusted signing key. If it does not, this machine cannot rejoin the tailnet
      after the wipe: copy `/var/lib/tailscale/tailscaled.state` into the vault first
      (`sudo cp` it to `/mnt/hdd-1/nixos-files/`), or disable tailnet lock.
- [ ] **The three checkouts agree**: `~/nixos`, `/mnt/hdd-1/nixos-files/nixos`, the T7's
      `nixos-files/nixos`, and GitHub, all on the same commit, `git status` clean.
- [ ] **Last copy of `~/.claude`** into `nixos-files/nixos-claude/` on both drives.
- [ ] **Signed out**: `gh auth logout`, and `/logout` inside Claude Code.
- [ ] **You accept losing**: the last 14 days of logs on the SSD beyond what was archived,
      the Sunshine/Moonlight pairing, Steam installs, browser profiles, shell history.

Then shut down normally. Leave the T7 and the USB stick plugged in.

## Part 2. Boot the USB stick

1. Power on and press the firmware boot-menu key as the MSI logo appears (F11 on this
   board; Del opens the full firmware setup instead).
2. Pick the USB stick, `nixos-graphical-26.05-x86_64`.
3. If the firmware refuses it with a Secure Boot message: open the setup (Del), find
   Secure Boot under the Windows/boot settings, set it to Disabled, save, and try again.
   Turn it back on after Part 5 is done.
4. You land on a normal desktop running from the stick. **Ignore the installer icon on
   it.** That wizard installs a generic NixOS with its own disk layout, which would not
   match the repo. Everything happens in a terminal instead.
5. Open the terminal app (search for "Terminal" or "Konsole"). Become root; on the stick
   this asks no password:

   ```sh
   sudo -i
   ```

6. Plug the ethernet cable in if it is not. Check the network:

   ```sh
   ping -c 1 cache.nixos.org
   ```

   One reply line means you are online. If not, the network icon in the panel connects
   Wi-Fi.

## Part 3. Wipe the SSD and install

Six commands, one at a time. Each says what you should see.

**1. Mount the T7 and copy the repo into the stick's memory.** The copy is under 1 GB.

```sh
mkdir -p /t7 && mount -o uid=1000,gid=100 /dev/disk/by-label/T7\\x20Shield /t7
ls /t7/unencrypted/nixos-files
cp -r /t7/unencrypted/nixos-files/nixos /root/nixos
```

You should see `nixos  nixos-claude  nixos-install-cache  nixos-logs` from the `ls`. If the
mount says the device is busy or already mounted, the desktop mounted it for you; then use
`/run/media/nixos/T7 Shield` in place of `/t7` in every command that follows.

**2. Wipe the SSD, encrypt it, format it.** This is the point of no return for the SSD.

```sh
export NIX_CONFIG="experimental-features = nix-command flakes"
nix run github:nix-community/disko/ff8702b4de27f72b4c78573dfb89ec74e36abdf1 -- \
  --mode destroy,format,mount --flake /root/nixos#nixos
```

It is quiet for a few minutes first (downloading the tool and reading the repo). Then it
prints the disk layout and asks you to confirm. Check that the disk it names is
`nvme-WDC_WDS100T2B0C-00PXH0_SERIAL-REDACTED` and nothing else, and answer yes. Next it asks
`Enter password for /dev/disk/by-partlabel/disk-root-luks:` twice. This is the NEW root
passphrase. Invent it now, type it (nothing is echoed), and put it in Bitwarden as
"nixos root LUKS passphrase" before you do anything else. When the command returns, the
SSD is formatted and mounted under `/mnt`.

**3. Look at what it made.**

```sh
lsblk /dev/disk/by-id/nvme-WDC_WDS100T2B0C-00PXH0_SERIAL-REDACTED
findmnt -R /mnt
```

The first shows two partitions, the second with `cryptroot` under it. The second shows
`/mnt`, `/mnt/nix`, `/mnt/home` on `/dev/mapper/cryptroot` and `/mnt/boot` on the small
partition. If any of the four is missing, stop and rerun command 2.

**4. Install the system.** The long one.

```sh
nixos-install --flake /root/nixos#nixos --root /mnt --no-root-password --no-channel-copy
```

It downloads most of the system from the public Nix cache (10 to 15 GB) and compiles the
custom pieces (the patched window manager, the Quickshell apps, the sandbox wrappers) onto
the new disk, then writes the bootloader. Expect about an hour and a wall of "copying path"
and "building" lines. Two things are normal: warnings from sops that secrets cannot be
decrypted (the age key is not there yet), and long pauses on big builds. The last line is
`installation finished!`.

If it stops with an error, read the last ten lines. A network drop or a cache timeout is
fixed by running the exact same command again; it continues where it stopped. An error
that names a file in the repo means a bug in the config; fix it from the Mac, push, copy
the repo again (command 1's last line, after `rm -rf /root/nixos`), rerun command 4.

**5. Set your login password.** The repo does not carry one, so without this the login
screen accepts nothing.

```sh
nixos-enter --root /mnt -c 'passwd simmeringc'
```

Type the new login password twice.

**6. Unmount and reboot.**

```sh
umount -R /mnt && cryptsetup close cryptroot && reboot
```

Pull the stick out when the screen goes dark.

## Part 4. First boot

1. Boot-menu key (F11), pick **Linux Boot Manager**. The stick's own entry may still be
   listed if it is plugged in; not that one.
2. A plain text line asks for the passphrase for `disk-root-luks`. Type the root
   passphrase from Bitwarden; nothing is echoed. A wrong one just asks again.
3. The login screen. User `simmeringc`, the password from Part 3 step 5. The desktop
   comes up as it always did.
4. Open a terminal and put Windows back first in the firmware boot order:

   ```sh
   sudo efibootmgr
   ```

   Note the four-digit numbers of `Windows Boot Manager` and `Linux Boot Manager`, then
   (with your numbers, Windows first):

   ```sh
   sudo efibootmgr -o 0000,0004,0005,0001
   ```

5. Restore the age key from Bitwarden. It is the whole `keys.txt`, three lines, the last
   one starting `AGE-SECRET-KEY-1`:

   ```sh
   mkdir -p ~/.config/sops/age && chmod 700 ~/.config/sops/age
   gnome-text-editor ~/.config/sops/age/keys.txt
   ```

   Paste, save, close, then `chmod 600 ~/.config/sops/age/keys.txt`.
6. Bring the repo home. The T7 mounts itself when you click it in Dolphin, at
   `/run/media/simmeringc/T7 Shield`:

   ```sh
   cp -r "/run/media/simmeringc/T7 Shield/unencrypted/nixos-files/nixos" ~/nixos
   gh auth login
   sudo nixos-rebuild switch --flake ~/nixos#nixos
   ```

   The rebuild should download nothing; it decrypts the secrets now that the key is back.
7. Check the disk is what it should be:

   ```sh
   lsblk
   sudo cryptsetup luksDump /dev/disk/by-partlabel/disk-root-luks | grep -A1 Keyslots
   ```

   `lsblk` shows `cryptroot` under the SSD with `/`, `/nix` and `/home` on it. The dump
   shows one keyslot.
8. Open the vault by hand (no automount, by decision):

   ```sh
   sudo systemctl restart systemd-cryptsetup@hdd1 && sudo mount /mnt/hdd-1 && ls /mnt/hdd-1
   ```

9. `security-surface` and `confinement-verify` should both pass.
10. `sudo tailscale up`, then sign the new node from the Mac. Pair Moonlight again if the
    remote desktop is wanted (`subsystems/remote-desktop/2026-08-17_pairing-runbook.md`).
11. Claude memory, if wanted, is the `projects/` folder only:

    ```sh
    mkdir -p ~/.claude && cp -r "/run/media/simmeringc/T7 Shield/unencrypted/nixos-files/nixos-claude/projects" ~/.claude/
    ```

    Only that folder. Home Manager owns `CLAUDE.md`, `commands`, `scripts` and `skills/*`
    in `~/.claude` as symlinks, and copying the whole folder over them breaks the next
    rebuild.
12. If Secure Boot was turned off in Part 2, turn it back on now and reboot once to prove
    the new system boots under it.

Then update the "Status" section below and the handoff notes.

## If something goes wrong

| what you see | what it means | what to do |
|---|---|---|
| the stick will not boot | Secure Boot | Part 2 step 3 |
| command 2 names a different disk | wrong layout copied | stop; the repo on the T7 is not the one that shipped this runbook; check `git -C /root/nixos log -1` |
| command 2 or 4 fails on the network | no internet on the stick | fix the connection, or use the no-network fallback below |
| command 4 fails naming a repo file | a config bug | fix from the Mac, push, recopy, rerun command 4 |
| first boot: passphrase rejected every time | typo at format time | boot the stick again and start from command 2 (nothing is lost; the SSD held nothing) |
| first boot: login rejected | password not set | boot the stick, mount the T7, then `cryptsetup open /dev/disk/by-partlabel/disk-root-luks cryptroot`, `mount -o subvol=/@ /dev/mapper/cryptroot /mnt`, and Part 3 step 5 again |
| rebuild in Part 4 complains about secrets | age key missing or wrong | Part 4 step 5 again; the key must be the one Bitwarden holds from the last roll |

There is nothing to roll back to on the SSD once command 2 has run, and nothing that needs
rolling back: Windows boots from its own disk, every input to the install is on the T7,
and commands 2 to 6 can be repeated from the top.

## Fallback: no network on the stick

The T7 and the HDD each carry `nixos-files/nixos-install-cache/`, the system exactly as it
was built on this machine from the commit named inside it (`nixos-version
--configuration-revision` on the installed system says which). Two one-line files beside
it, `SYSTEM` and `FORMAT`, name the store paths. Replace commands 2 and 4 with:

```sh
CACHE="file:///t7/unencrypted/nixos-files/nixos-install-cache"
SYSTEM=$(cat /t7/unencrypted/nixos-files/nixos-install-cache/SYSTEM)
FORMAT=$(cat /t7/unencrypted/nixos-files/nixos-install-cache/FORMAT)

# 2. the format script from the cache (458 MiB into memory), then run it
nix copy --from "$CACHE" --no-check-sigs "$(dirname "$(dirname "$FORMAT")")"
"$FORMAT"

# 4. the whole system, T7 -> the new disk (16 GiB read, 39 GiB written), then make it
#    the profile and install the bootloader
nix copy --from "$CACHE" --to "local?root=/mnt" --no-check-sigs "$SYSTEM"
nixos-install --root /mnt --no-root-password --no-channel-copy --system "$SYSTEM"
```

The paths are not written here because the system path embeds the git revision it was
built from (`system.configurationRevision`, base/generations.nix), so a commit that named
the path would change the path. The cache is a snapshot; after the first boot the repo
rebuild supersedes it and the folder can be deleted from both drives.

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
  exported to the T7 as a binary cache. Gates open.
- 2026-09-03 05:20: procedure flipped. The cache had been written up as the install and
  the plain `nixos-install --flake` as the fallback, on the claim that the 39 GiB closure
  would not fit the installer's 30 GiB of RAM. Wrong: the installer builds onto the new
  disk, not into memory. The plain install is the procedure; the cache stays as the
  no-network fallback, now on the HDD as well as the T7.
- 2026-09-03 06:00: rewritten as a walkthrough to be followed without an assistant:
  the pre-shutdown checklist, the firmware keys, what each command prints, the failure
  table. Final backups ran the same night (`ssd1` snapshot `fedc1942`; `hdd1` and the log
  archive in the run log). The full key roll follows the backups; the reinstall follows
  the roll.
