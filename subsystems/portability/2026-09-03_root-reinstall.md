# 2026-09-03_root-reinstall.md: wiping the root SSD and reinstalling from this flake

_Written 2026-09-03. The root SSD is wiped and NixOS is reinstalled from this repo with an
encrypted root, so nothing from the old home survives and the disk is encrypted at rest.
The Windows disk is untouched and stays the firmware default. The box stays usable._

_Rewritten 2026-09-03 21:00 after the reinstall actually ran, to record the procedure that
worked rather than the one first drafted. The parts are in the order you execute them.
Everything that failed on the day is in "If something goes wrong"; the running record is
"Status"._

## What this does, in one paragraph

This machine boots from a 1 TB NVMe SSD (a WD Blue SN550; not the 4 TB WD Blue hard disk,
which is the vault and is never touched). That SSD is wiped, given an encrypted container,
and NixOS is installed into it from this repo. Every program and setting comes back,
because the repo describes all of it. Your home directory starts empty. Windows, on its
own disk, never notices. Afterwards the machine asks for a passphrase at every boot, until
Part 6 hands that to the TPM.

| before (2026-08-05 install) | after |
|---|---|
| plain, unencrypted root filesystem | LUKS2 container, btrfs inside, three subvolumes (`@` `/`, `@nix`, `@home`), declared in `hardware/nixos-scepter.nix` |
| root readable by anyone with the disk | passphrase at boot from this part; TPM2 unlock and Secure Boot landed the same night, Parts 6 and 7 |
| home full of app state, the age key, a signed-in shell | home empty; the age key comes back from Bitwarden by hand |
| swapfile with a random key per boot | same, on btrfs (nixpkgs creates it with nocow) |

The design is the one fixed in 2026-08 (`subsystems/storage/2026-08-08_backup-encryption-plan.md`,
"Encryption model", and `backlog/2026-08-19_staged-rollout.md` steps 3 and 5). One change
from that plan: no `nixos-anywhere`, which installs over SSH from a second machine; the
live USB can run the commands itself, and the Mac drives it over Tailscale (Part 3).

**Shape of the day, and roughly how long each part takes:**

| part | what | time |
|---|---|---|
| 1 | pre-shutdown checklist | 20 min |
| 2 | boot the stick | 5 min |
| 3 | stick on the tailnet, so the Mac can drive | 10 min |
| 4 | wipe, encrypt, install the cached system | 20 min |
| 5 | first boot, then rebuild to HEAD | ~1 h, mostly unattended |
| 6, 7 | TPM2 unlock and Secure Boot, in the reinstall order given in Part 7 | 30 min, three reboots |

## Part 1. Before you shut this machine down

Everything below must be true. Check each one.

- [ ] **Both backups ran** (the final run of 2026-09-02/03; the log is at
      `nixos-files/nixos-logs/2026-09-02_final-parking-run.log` on the HDD).
- [ ] **The keys were rolled** (`rotate-keys`, the full run) and every value from the
      `~/rotation-*.txt` file is in Bitwarden. Then that file was shredded.
- [ ] **Bitwarden has**: the age key (the whole `keys.txt`), the vault passphrase, the vault
      header `luks-header-hdd-1_<stamp>.img` as an attachment, the restic password, the B2
      key ids. The old 2026-08-17 header attachment is deleted.
- [ ] **The header copies are where the record says.** The rule is Bitwarden only; on
      2026-09-03 its uploads were broken, so both headers sit in
      `nixos-files/drive-boot-keys/` on the HDD and the T7 instead (the handoff notes, the
      `drive-boot-keys/` row of "Where everything is"; the T7 lock-up step puts that copy
      inside its encryption). Once they are attached in Bitwarden, shred the drive copies.
- [ ] **The Secure Boot signing keys are backed up and current**: `sbctl-keys_*.tar.gz`
      in `drive-boot-keys/` on both drives (a tar of `/var/lib/sbctl`). Without it the
      reinstalled system cannot sign anything the firmware will accept, and the only way
      out is a Setup Mode trip with new keys (Part 7 steps 1 to 4 from scratch).
- [ ] **The install cache is current.** `nixos-files/nixos-install-cache/` on both the T7
      and the HDD, holding the system you want to land on. Part 4 installs *this*, not
      HEAD, so a stale cache means a longer rebuild in Part 5. Check the commit inside it
      against HEAD.
- [ ] **Tailnet lock.** On the Mac, `tailscale lock status` must show its own key as
      `tlpub:a186ab17` (prefix) among the trusted signing keys, or nothing can rejoin the tailnet
      after the wipe. Write down this box's own lock key too ("This node's tailnet-lock
      key"): it dies with the SSD and gets removed from the trusted set in Part 5. Confirm
      the tailnet-lock **disablement secrets** are in Bitwarden; they are the only way back
      if every signing key is lost at once.
- [ ] **The three checkouts agree**: `~/nixos`, `/mnt/hdd-1/nixos-files/nixos`, the T7's
      `nixos-files/nixos`, and GitHub, all on the same commit, `git status` clean.
- [ ] **Last copy of `~/.claude`** into `nixos-files/nixos-claude/` on both drives.
      Without the credential file, the caches, what Home Manager owns (symlinks back into
      this repo) and the background jobs' temp trees, which hold source checkouts with
      `:` in file names that exFAT refuses:

      ```sh
      rsync -a --exclude='.credentials.json' --exclude='mcp-needs-auth-cache.json' \
        --exclude='cache/' --exclude='image-cache/' --exclude='paste-cache/' \
        --exclude='session-env/' --exclude='shell-snapshots/' --exclude='jobs/*/tmp/' \
        --exclude='CLAUDE.md' --exclude='commands' --exclude='scripts' --exclude='skills' \
        ~/.claude/ /mnt/hdd-1/nixos-files/nixos-claude/
      ```

      Then the HDD's `nixos-files/` into the T7's unlocked vault (`rsync -rt
      --modify-window=2 --delete --exclude='/nixos/'` to
      `~/.local/share/Cryptomator/mnt/encrypted/nixos-files/`; the checkout goes by git, and the
      vault keeps no modes) and prove it: file lists, then a checksum over each folder.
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
   **Leave it off.** The freshly installed system boots an unsigned systemd-boot until
   Part 7 has run again; with Secure Boot enforced the firmware refuses it and the
   machine does not boot. Part 7 step 4 is what turns it back on.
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

**The stick is a RAM disk.** Its whole filesystem lives in memory: a reset loses the
browser session, anything copied to `/root`, its Tailscale identity, and any SSH key you
installed. It loses nothing on the SSD, the T7 or the HDD, so a reset is cheap. This
matters in Part 4, where building on the stick can exhaust that memory.

## Part 3. Put the stick on the tailnet (recommended)

Lets the Mac drive the rest over SSH, which is how 2026-09-03 actually went: copy and paste
from Bitwarden, keep a log, and survive the stick's desktop locking up. Everything here is
RAM and dies with the stick; the tailnet *node* it creates outlives it, so delete it in
Part 5.

```sh
export NIX_CONFIG="experimental-features = nix-command flakes"
nix shell nixpkgs#tailscale
modprobe tun
mkdir -p /var/lib/tailscale
tailscaled --state=/var/lib/tailscale/tailscaled.state >/tmp/tailscaled.log 2>&1 &
tailscale up --hostname=nixos-live
```

Open the URL it prints in the stick's browser and sign in. Booting the stick a second time
(after a reset): the earlier `nixos-live` entry still exists, so use a fresh name
(`--hostname=nixos-live2`) or delete the old one in the admin console first.

If `tailscale lock status` on the Mac lists the node as locked out, sign it there:
`tailscale lock sign nodekey:<key>`. On 2026-09-03 neither stick session needed this.

The stick's `sshd` is already running and root accepts keys. From the Mac:

```sh
ssh-keygen -t ed25519 -N "" -f ~/.ssh/nixos-live   # fresh for each reinstall; deleted after (throwaways)
tailscale file cp ~/.ssh/nixos-live.pub nixos-live:      # or nixos-live2:, whatever it is named
```

and on the stick:

```sh
tailscale file get /root/ && mkdir -p /root/.ssh && chmod 700 /root/.ssh
cat /root/nixos-live.pub >> /root/.ssh/authorized_keys && chmod 600 /root/.ssh/authorized_keys
```

Then `ssh -i ~/.ssh/nixos-live root@nixos-live` from the Mac.

**Run anything long detached**, so an SSH drop cannot kill it:

```sh
nohup setsid <command> > /root/<name>.log 2>&1 < /dev/null &
echo $! > /root/<name>.pid
```

Under load the stick can take 30 s to answer an SSH banner; that is not a failure.

## Part 4. Wipe the SSD and install

Six steps. Each says what you should see.

**1. Open the vault and copy the repo into the stick's memory.** Under 1 GB. The vault
(the HDD) is the install source since the T7 became a Cryptomator vault on 2026-09-04
(`../storage/2026-09-04_t7-lock.md`): the stock installer has `cryptsetup` and nothing
that opens Cryptomator. The vault passphrase is in Bitwarden.

```sh
cryptsetup open /dev/disk/by-label/hdd-1-luks hdd1
mkdir -p /vault && mount /dev/mapper/hdd1 /vault
ls /vault/nixos-files
cp -r /vault/nixos-files/nixos /root/nixos
```

With a network, the T7 works too: `nix shell nixpkgs#cryptomator-cli`, then
`cryptomator-cli unlock --password:stdin --mounter=org.cryptomator.frontend.fuse.mount.LinuxFuseMountProvider --mountPoint=/t7 "/run/media/<user>/T7 Shield/t7-encrypted"`
and the same paths under `/t7`.

The `ls` should show `drive-boot-keys  nixos  nixos-claude  nixos-install-cache  nixos-logs`.
If the mount
says busy or already mounted, the desktop mounted it for you: use the path it chose in
place of `/vault` everywhere below. Doing this step twice:
`rm -rf /root/nixos` first, or the second `cp -r` nests a copy inside the first.

**2. Make sure nothing on the SSD is mounted.** The stick's desktop auto-mounts every
filesystem it can see, the old root included, and a mounted partition makes step 3 fail
half-way through. This is the single most likely thing to go wrong.

```sh
systemctl stop udisks2
grep nvme0n1 /proc/mounts
```

Nothing printed means you are clear. If a line comes back, unmount that path and check
again. Stopping `udisks2` prevents new auto-mounts but does not undo existing ones.
`umount: target is busy` is in the failure table; `fuser` and `lsof` are not on the stick.

**3. Wipe the SSD, encrypt it, format it.** The point of no return for the SSD.

```sh
export NIX_CONFIG="experimental-features = nix-command flakes"
nix run github:nix-community/disko/ff8702b4de27f72b4c78573dfb89ec74e36abdf1 -- \
  --mode destroy,format,mount --flake /root/nixos#nixos-scepter
```

Quiet for a few minutes first (fetching the tool, reading the repo). Then it prints the
layout and asks you to confirm. **Check that the disk it names is
`nvme-WDC_WDS100T2B0C-00PXH0_SERIAL-REDACTED` and nothing else**, then answer yes. It asks
`Enter password for /dev/disk/by-partlabel/disk-root-luks:` twice: this is the NEW root
passphrase. Invent it now, type it (nothing is echoed), and put it in Bitwarden as
"nixos root LUKS passphrase" before doing anything else.

Re-running after a failure, when the SSD is already formatted and you only want it mounted,
use `--mode mount` instead. It never destroys, and it asks for the passphrase.

**4. Look at what it made.**

```sh
lsblk /dev/disk/by-id/nvme-WDC_WDS100T2B0C-00PXH0_SERIAL-REDACTED
findmnt -R /mnt
```

Expect two partitions with `cryptroot` under the second, and four mounts: `/mnt`,
`/mnt/nix`, `/mnt/home` on `/dev/mapper/cryptroot`, `/mnt/boot` on the small one. If any of
the four is missing, stop and rerun step 3.

**5. Install the cached system.** This copies the system the vault's cache already holds and
compiles nothing. It took 20 seconds on 2026-09-03 with most paths already on the SSD;
budget 10 to 20 minutes onto an empty one.

```sh
CACHE="file:///vault/nixos-files/nixos-install-cache"
SYSTEM=$(cat /vault/nixos-files/nixos-install-cache/SYSTEM)
nix copy --from "$CACHE" --to "local?root=/mnt" --no-check-sigs "$SYSTEM"
nixos-install --root /mnt --no-root-password --no-channel-copy --system "$SYSTEM"
```

One `copying path` line per store path, then the bootloader, then `installation finished!`.

**What you are installing is the commit named inside the cache, not HEAD**, and its secrets
are encrypted to the age key of that commit. Part 5 brings it to HEAD and does the
compiling there, on a machine with real swap. Do not try to compile HEAD on the stick; the
appendix explains why and what it costs.

**6. Set the login password, then unmount and reboot.** The repo carries no password, so
without this the login screen accepts nothing.

```sh
nixos-enter --root /mnt -c 'passwd simmeringc'
umount -R /mnt && cryptsetup close cryptroot && reboot
```

Put the login password in Bitwarden. Pull the stick out when the screen goes dark.

## Part 5. First boot and rebuild

**Read this before starting.** You are booting the *cached* system, not HEAD. Expect: no
keybinds, no terminal on Mod+T, sops warnings, services that need secrets staying down.
None of it is broken; step 6 fixes all of it. The steps below are in the order that
worked.

1. **Boot menu** (F11), pick **Linux Boot Manager**. Not the stick's entry, if it is still
   plugged in.
2. **Passphrase.** A plain text line asks for `disk-root-luks`. Type the root passphrase
   from Bitwarden; nothing is echoed, a wrong one just asks again. A passphrase at every
   boot is what a fresh install does until Part 6 has run again; this line stays because
   every reinstall's first boots use it.
3. **Log in** as `simmeringc` with the password from Part 4 step 6.
4. **Get a terminal.** The cached generation can be missing the store path its niri config
   symlinks to, so niri starts with no binds and Mod+T does nothing. Any of:

   ```sh
   niri msg action spawn -- ghostty      # from any shell that can reach the session
   ```

   a TTY (`Ctrl+Alt+F2`, back with `Ctrl+Alt+F1`), or SSH from the Mac. **Tailscale SSH
   gives root directly** under the default ACL, which is how the Mac drove all of Part 5 on
   2026-09-03:

   ```sh
   sudo tailscale set --ssh         # only on a generation older than network/tailscale.nix's flag
   ssh root@<this-box>              # from the Mac: no key, no password
   ```

   `network/tailscale.nix` keeps it on at every daemon start, so on the rebuilt system
   nothing needs typing; the cached generation may predate the flag.

   Driving it as root over SSH: root's `PATH` is `/run/current-system/sw/bin` and carries
   neither `git` nor `efibootmgr`. Use `/etc/profiles/per-user/simmeringc/bin/git` and
   `ls -d /nix/store/*efibootmgr*/bin/efibootmgr`. `udisksctl` also fails over SSH (no
   polkit agent), so mount by hand.

5. **Check the firmware boot order. Usually a no-op.** systemd-boot's installer generally
   leaves Windows first already:

   ```sh
   sudo efibootmgr | grep -E "BootOrder|^Boot0"
   ```

   If Windows is the first id in `BootOrder`, do nothing. If not, reorder with *your own
   numbers*, Windows first: `sudo efibootmgr -o <windows>,<linux>,<rest>`. The ids change
   between boots; naming one that does not exist makes the whole command a silent no-op.

6. **Bring the repo home and rebuild.** This is the hour, and the step that gives you your
   machine back. The vault is opened by hand (its keyfile is not on this fresh system
   yet, so it asks for the passphrase):

   ```sh
   sudo cryptsetup open /dev/disk/by-label/hdd-1-luks hdd1 && sudo mkdir -p /mnt/hdd-1 && sudo mount /dev/mapper/hdd1 /mnt/hdd-1
   cp -r /mnt/hdd-1/nixos-files/nixos ~/nixos

   nohup setsid sudo nixos-rebuild switch --flake ~/nixos#nixos-scepter > ~/rebuild.log 2>&1 &
   tail -f ~/rebuild.log
   ```

   It compiles the custom pieces (window manager, Quickshell apps, sandbox wrappers). Safe
   here where the stick was not: this machine has ~77 GiB of swap and a real disk.

   Two things the original recipe asked for that you **do not need yet**:
   - `gh auth login`; the flake is a local checkout and builds off disk.
   - the age key: sops decrypts at *activation*, not build time, so the rebuild builds and
     switches without it. You get warnings and secret-dependent services stay down; the
     desktop comes back regardless.

7. **Log out and back in.** Keybinds, terminal and the desktop are yours again.

8. **Restore the age key** whenever Bitwarden is to hand (the Mac or a phone is fine, it
   does not have to be this box). The whole `keys.txt`, three lines, the last starting
   `AGE-SECRET-KEY-1`:

   ```sh
   mkdir -p ~/.config/sops/age && chmod 700 ~/.config/sops/age
   nano ~/.config/sops/age/keys.txt
   chmod 600 ~/.config/sops/age/keys.txt
   sudo nixos-rebuild switch --flake ~/nixos#nixos-scepter    # re-run, now with secrets
   ```

   The public-key line must read
   `age19y6sf74duda0aw96qgqyg4q024nmghe4hz6ucawn3e68x8jv6gssc6z5nq`, the recipient in
   `.sops.yaml`. A different one means the wrong key and nothing will decrypt.

9. **Check the disk:**

   ```sh
   lsblk
   sudo cryptsetup luksDump /dev/disk/by-partlabel/disk-root-luks | grep -A1 Keyslots
   ```

   `cryptroot` under the SSD carrying `/`, `/nix`, `/home`; one keyslot.

10. **Open the vault by hand** (no automount, by decision):

    ```sh
    sudo systemctl restart systemd-cryptsetup@hdd1 && sudo mount /mnt/hdd-1 && ls /mnt/hdd-1
    ```

11. **`security-surface` and `confinement-verify`** should both pass.

12. **Tailscale cleanup and lock keys.** In the admin console (login.tailscale.com) delete
    the dead nodes: the old box's entry, and any `nixos-live*` from Part 3. The old entry
    must go before this box can take its name: otherwise it registers as `nixos-1`.

    Then rotate the signing key. Lock keeps a small set of trusted signing keys; this box's
    private half died with the SSD. On this box, `sudo tailscale lock status` prints "This
    node's tailnet-lock key: tlpub:<new>". On the Mac, **add the new key before removing
    the dead one**, so the trusted set never drops to a single key:

    ```sh
    tailscale lock add tlpub:<new>
    tailscale lock remove tlpub:<old>
    tailscale lock status
    ```

    Known keys as of 2026-09-03: the Mac is
    `tlpub:a186ab17fd929736385edadeb59a48cca83b71af2c5cfba017b4fa27c0072d48`; the rebuilt
    box is
    `tlpub:df40b8db16eb2a613dca6466e03a06f3b4b8e76099796ae41315d35effdb2942`; the dead
    pre-wipe key, never to be re-trusted, is
    `tlpub:4a73e299a7547f8f8b79579dbb2d3d82b04fcc521389db2b19587da8340a27c0`.

    Tailscale SSH stays on: `network/tailscale.nix` applies `--ssh` through
    `services.tailscale.extraSetFlags` at every daemon start, so the Mac's root access
    survives rebuilds and re-registrations. Tailnet lock is the planned control on the
    account side; until it is on, the Tailscale login is a root credential for this box.

    _Correction, 2026-09-03 (same day, later):_ the lock **is** on and was on before this
    reinstall; `tailscale lock status` prints "Tailnet Lock is ENABLED", and this step's own
    key rotation only makes sense because of it. The Tailscale login alone therefore cannot
    add a node. The tailnet as a whole, lock included, is now recorded in
    `subsystems/network/2026-09-03_tailnet-and-tailcat.md`.

    **Then disable key expiry for the new node.** Every reinstall registers a fresh node,
    and a fresh node has expiry on (180 days). In the admin console open the `nixos`
    machine, "Disable key expiry". Check on the box:

    ```sh
    tailscale status --json | grep KeyExpiry   # the Self entry must read null (older builds print the zero time)
    ```

    Skipped on 2026-09-03 and caught after the fact: the new node was minted expiring
    2027-03-03; disabled 2026-09-04, `Self.KeyExpiry` reads null. If this fires while away,
    the tailnet, Sunshine and Tailscale SSH all die at once and the fix needs physical
    access, which is the one thing a reinstall runbook exists to avoid.

    Re-pair Moonlight if the remote desktop is wanted
    (`subsystems/remote-desktop/2026-08-17_pairing-runbook.md`).

13. **Claude Code's state**, if wanted. `projects/` (memory) at least; on 2026-09-04 the
    rest was brought over too and the working set is: `projects`, `history.jsonl`,
    `sessions`, `file-history`, `plans`, `tasks`, `feedback`, and `settings.json` (model,
    effort level, theme, the permission-prompt choice: app-managed, not declared). Copy
    what does not exist yet and merge the two that accumulate:

    ```sh
    B="/mnt/hdd-1/nixos-files/nixos-claude"
    mkdir -p ~/.claude
    for d in projects sessions file-history plans tasks feedback; do rsync -a --ignore-existing "$B/$d/" ~/.claude/$d/; done
    cat "$B/history.jsonl" ~/.claude/history.jsonl 2>/dev/null > ~/.claude/h && mv ~/.claude/h ~/.claude/history.jsonl
    jq -s '.[0] * .[1]' "$B/settings.json" ~/.claude/settings.json > ~/.claude/s && mv ~/.claude/s ~/.claude/settings.json
    ```

    Never the whole folder. Home Manager owns `CLAUDE.md`, `commands`, `scripts` and `skills/*`
    in `~/.claude` as symlinks; copying the whole folder over them breaks the next rebuild.

14. **Secure Boot stays off.** Turning it on now blocks the boot: the loader is unsigned
    until lanzaboote has signed it. Part 7 (on a reinstall, the shorter order at its end)
    restores the signing keys, switches to signed images, and is the one that turns
    Secure Boot on. An earlier version of this line said the opposite and was a trap.

15. Update "Status" below, the key-rolling checklist, and the handoff notes.

### What a fresh home looks like after the rebuild, and what is still by hand

Verified 2026-09-03, the evening after the reinstall, by living on the empty home. Each
line below was found missing that evening and is declared now; none of them needs a step
here. If one is wrong at the next reinstall, the module named is where it is fixed.

| comes back on its own | declared in |
|---|---|
| pointer warm white, not orange (clamp mode `warm`, ramps at unity) | `desktop/niri/srgb-clamp/`, host `warmLayer.outputDefaults` |
| bar transparent, no tint, lanes at the left, no window-title widget | `desktop/niri/noctalia-bar-background.nix`, `noctalia-bar-order.nix` |
| clipboard history recorded | `desktop/niri/niri-clipboard.nix` |
| Dolphin: Places panel only, Details view | `storage/file-manager/dolphin/` seeds |
| voxtype's speech model | `ai/voxtype/voxtype.nix` (store) |
| one workspace with one lane at every start | `desktop/niri/niri-desktops/fresh-session.nix` |
| nightly log archive to `~/nixos-logs` | `security/log-archive/`, host |
| `gh` opens links without hanging on Brave | `dev/git.nix` |
| Tailscale SSH on | `network/tailscale.nix` |
| Sunshine streams DP-2 on NVENC (sunshine.conf) | `network/sunshine.nix` seed |

Still by hand, each already a step above: the age key (step 8), the vault mount (step
10), `gh auth login` and `sudo tailscale up` (steps 6 and 12), the Sunshine web UI
login and the Moonlight PIN (remote-desktop pairing runbook §2 and §4), Claude memory
(step 13), Claude Code's own sign-in (`claude`, then `/login`, a browser login like
gh's), and the boot chain: the signing keys restored, Secure Boot turned on in the
firmware, and the TPM keyslot enrolled (Parts 6 and 7, in the reinstall order at the end
of Part 7). Nothing else.

This runbook is the whole procedure for THIS box's root disk, to be followed alone.
What it does not cover: the state of the machine between reinstalls and the work in
flight, which is the handoff notes; and a different machine, which is
`2026-08-19_machine-rebuild.md` and `2026-08-22_hardware-migration.md` beside this file
(the disk id, the stream output's plug and the colour calibration in here are this
hardware's).

## Part 6. TPM2 unlock (after the reinstall has settled)

Staged-rollout step 5, first half. After this the machine boots to the login screen with
no passphrase prompt; the passphrase stays as the fallback and everywhere else. The
module is `boot/tpm2-unlock.nix` (host: `my.boot.tpm2Unlock.enable`), which only makes
the initrd TRY the chip; the keyslot is enrolled here, by hand, once.

1. The switch that carries the module has happened, and the current root passphrase is
   to hand (Bitwarden, "nixos root LUKS passphrase").
2. Enrol. It asks for the passphrase to authorise the new slot, then seals a key in the
   TPM against PCRs 0+2+7 (firmware, option ROMs, Secure Boot policy; the choice and its
   cost are in the module header):

   ```sh
   sudo systemd-cryptenroll --tpm2-device=auto --tpm2-pcrs=0+2+7 /dev/disk/by-partlabel/disk-root-luks
   ```

   Then confirm two slots, one of them `systemd-tpm2`:

   ```sh
   sudo cryptsetup luksDump /dev/disk/by-partlabel/disk-root-luks | grep -E '^\s+[0-9]+: luks2|systemd-tpm2'
   ```

3. Re-take the root header, a keyslot changed: `rotate-keys root S6`. Then put the new
   header where the record says (Bitwarden; or `nixos-files/drive-boot-keys/` on both
   drives while Bitwarden uploads are broken) and shred the older root header wherever
   it sits. A header from before this step restores a disk the TPM cannot open.
4. Reboot. Expect: no passphrase prompt, straight to the login screen. If the prompt
   appears instead, the TPM refused (a firmware setting changed, or the enrolment did
   not take); type the passphrase, boot, and read
   `journalctl -b -u systemd-cryptsetup@cryptroot` for the reason. The passphrase always
   works; nothing here can lock you out.
5. Leave the passphrase lines in Part 4 step 2 and Part 5 step 2 as they are (a
   reinstall's first boots use them until this Part is repeated) and update the handoff notes.

After lanzaboote (Part 7) the measurements change: re-run step 2 with `--tpm2-pcrs=7`
after `--wipe-slot=tpm2`, then step 3 again.

## Part 7. Secure Boot with our own keys (lanzaboote)

Staged-rollout step 5, second half. After this the firmware boots only images signed by
this machine's keys, and the TPM slot is bound to that fact. Module `boot/secure-boot.nix`
(host: `my.boot.secureBoot.enable`), input `lanzaboote` pinned to a release in
`flake.nix`. Four reboots, one per stage; the rescue stick within reach for all of them.
This board is an MSI with AMI firmware: Del opens setup, F11 the boot menu.

**Before anything: Windows.** The Windows disk shares this firmware. If BitLocker is on
there, export its recovery key first (Windows: Settings, or `manage-bde -protectors
C: -get` in an admin prompt); enrolling our keys changes PCR 7 and BitLocker will ask for
it once. Windows itself keeps booting, because the Microsoft keys are enrolled alongside
ours.

1. **Keys.** With the option still off, switch (that installs `sbctl`), then:

   ```sh
   sudo sbctl create-keys
   ```

   Keys land in `/var/lib/sbctl`, root-only. They are part of what a reinstall must bring
   back: without them every generation is unsigned and the firmware refuses it, so add
   them to the key-rolling inventory and to Bitwarden (or the drives' `drive-boot-keys`
   folder while uploads are broken), as a tar of that directory.

2. **Signed images, Secure Boot still off.** Host: `my.boot.secureBoot.enable = true`,
   switch. lanzaboote signs every generation and installs its own loader. Check:

   ```sh
   sudo sbctl verify        # every EFI/Linux stub and the loader: signed
   sudo bootctl status      # root-only ESP, so sudo; Current Boot Loader: systemd-boot
   ```

   One red line is expected: `EFI/nixos/kernel-<version>.efi is not signed`. lanzaboote's
   per-generation images are small signed stubs that carry the hashes of the shared
   kernel and initrd files under `EFI/nixos/` and verify them before booting, so those
   files need no signature and `sbctl` does not know it. Anything else unsigned is a
   real finding. Do not delete `EFI/nixos/`: every stub boots from it.

   Reboot. The menu looks the same (lanzaboote honours the console mode and the forty
   generations). Secure Boot is still off, so nothing is enforced yet; this reboot proves
   the signed images boot at all.

3. **Enrol the keys.** In firmware setup (Del): Security, Secure Boot, mode "Custom",
   Key Management, and put the firmware in **Setup Mode**. On this MSI board the only
   way there is "Delete all Secure Boot variables" (done 2026-09-03); it also drops the
   forbidden list (dbx), which `enroll-keys` does not put back, so the dbx is restored
   separately afterwards (step 5). This board shows no "Image Execution Policy" option,
   so the FQ0001 quirk sbctl reports cannot be switched off in setup; the stick test in
   step 5 is what tells whether the board enforces. Leave Secure Boot itself disabled
   for this boot. Save, boot, then:

   ```sh
   sudo sbctl enroll-keys --microsoft
   sudo sbctl status        # Setup Mode: disabled; our keys and Microsoft's listed
   ```

   `--microsoft` keeps the Microsoft certificates: the 5080's option ROM and the Windows
   loader are signed by them, and dropping them is how people brick a desktop.

4. **Turn Secure Boot on.** Firmware setup again: Secure Boot enabled. Save, reboot.

   ```sh
   bootctl status | grep 'Secure Boot'   # enabled (user)
   ```

   If the firmware refuses to boot: Secure Boot off again in setup, boot, and read
   `sbctl verify` for the unsigned file.

5. **Re-bind the TPM.** PCR 7 changed, so the slot from Part 6 no longer unseals and the
   passphrase prompt is back (typing it at the prompt is the fallback; every wrong try
   is a red "Failed to activate" line and systemd retries). Re-enrol against PCR 7
   alone, which is now our policy:

   ```sh
   sudo systemd-cryptenroll --wipe-slot=tpm2 --tpm2-device=auto --tpm2-pcrs=7 /dev/disk/by-partlabel/disk-root-luks
   rotate-keys root S6
   ```

   Header to where the record says (both drives' `drive-boot-keys/`, older root header
   shredded). Reboot: no prompt, Secure Boot on. At that boot menu (F11), pick the
   unsigned USB stick once: it must be refused with a security violation. If it boots,
   the board runs unsigned images despite Secure Boot (FQ0001), and the TPM binding is
   the protection that remains.

6. **Dual-boot checkpoint: boot Windows once.** With Secure Boot enforcing our keys,
   Windows must still start (its loader is signed by the Microsoft certificates kept in
   step 3). Done 2026-09-04: it booted normally. If BitLocker is on there it asks for
   its recovery key once (the key exported before step 1); if Windows refuses to boot
   at all, the Microsoft keys were dropped at enrolment: Setup Mode again, step 3 with
   `--microsoft`.

7. **Checkpoint: secrets at the next boot.** Before any switch, `ls /run/secrets/vault/`
   must show the keyfile. It did not from 2026-09-03 to 2026-09-04 (the age key sits in
   `/home`, which the initrd did not mount before activation; `security/sops.nix` marks
   it needed for boot now). A boot without secrets shows up as the vault asking for its
   passphrase and, with restic on, failed backups.

   The forbidden list: after "Delete all Secure Boot variables" no live `dbx` exists,
   `enroll-keys` does not write one, and `fwupdmgr` offers nothing (no version to
   compare, and this board's db holds Microsoft's 2023 certificates, which fwupd files
   under a "dbx2" scheme LVFS does not carry yet). Write the firmware's own factory
   copy back, signed with our KEK, which the firmware now trusts:

   ```sh
   tail -c +5 /sys/firmware/efi/efivars/dbxDefault-8be4df61-93ca-11d2-aa0d-00e098032b8c > /tmp/dbxDefault.esl
   E=$(nix build nixpkgs#efitools --no-link --print-out-paths)/bin
   sudo $E/sign-efi-sig-list -k /var/lib/sbctl/keys/KEK/KEK.key -c /var/lib/sbctl/keys/KEK/KEK.pem dbx /tmp/dbxDefault.esl /tmp/dbx.auth
   sudo chattr -i /sys/firmware/efi/efivars/dbx-d719b2cb-3d3a-4596-a3bc-dad00e67656f 2>/dev/null; sudo $E/efi-updatevar -f /tmp/dbx.auth dbx
   ```

   On 2026-09-03 the factory list (BIOS 2.A07) held 431 entries and already contained
   all 416 of Microsoft's 2024-11-01 update, so it was the current list. Microsoft's
   own signed append was refused afterwards: its 2024 timestamp is older than our
   write, and this firmware enforces that on appends. If a newer Microsoft list is
   ever needed, apply it FIRST (its timestamp), then the factory list as an append.

   **Do this BEFORE step 5, or repeat step 5 after it.** The dbx is one of the Secure
   Boot variables PCR 7 measures, so writing it changes the value the TPM slot is sealed
   to, and the next boot asks for the passphrase (2026-09-04 00:50, found this way).
   The same holds for any later change to PK, KEK, db or dbx: re-seal, re-take the
   header.

8. Update "Status" here, the handoff notes, the staged rollout, and the encryption model.

9. **BIOS password.** Everything in Parts 6 and 7 can be switched off by anyone who
   reaches the firmware setup, so a setup password is the lock on the locks. Set
   2026-09-04: MSI's administrator password, which gates setup and the boot menu (a user
   password would prompt at every power-on, which this machine does not want); recorded
   in Bitwarden beside the root passphrase. It does not touch PCR 7. Still to learn:
   whether a firmware update keeps it. On a reinstall it is already in place; on a new
   board, set it here.

**Reinstall from here on.** Part 2 step 3 (Secure Boot off for the stick) still holds:
the stick is unsigned, and so is the freshly installed system's loader. The firmware
keeps our enrolled keys across a disk wipe, so on a reinstall the order is shorter than
the first time and runs Part 7 before Part 6:

1. After Part 5 (the rebuild at HEAD, Secure Boot still off), restore the signing keys
   from the inventory, before `my.boot.secureBoot` is switched on:

   ```sh
   sudo tar -C /var/lib -xzf /mnt/hdd-1/nixos-files/drive-boot-keys/sbctl-keys_<date>.tar.gz
   sudo sbctl status        # Owner GUID must match the one the firmware holds
   ```

   The host already carries `my.boot.secureBoot.enable = true`, so the rebuild in Part 5
   would have failed to sign without the keys; if it did, restore them and switch again.
2. `sudo sbctl verify`, then Part 7 step 4: Secure Boot on in setup, reboot,
   `bootctl status` says enabled. No Setup Mode trip and no enrolment: the keys in the
   firmware are the ones just restored. If `sbctl status` shows a different owner GUID
   or no keys, the firmware was reset; then Part 7 steps 3 and 4 in full.
3. Part 6 once, against PCR 7 directly (`--tpm2-pcrs=7`; enforcement is already on), then
   `rotate-keys root S6` for the header, then the reboot that proves the no-prompt boot.
4. Part 7 steps 5 to 7 (the dbx, the Windows boot, the secrets at boot) and step 9, the
   BIOS password, which the firmware keeps across a disk wipe.

Part 4 step 2 and Part 5 step 2 still describe the passphrase prompt: it is what every
reinstall's first boots use until step 3 here has run.

## If something goes wrong

| what you see | what it means | what to do |
|---|---|---|
| the stick will not boot | Secure Boot | Part 2 step 3 |
| Part 4 step 3 names a different disk | wrong layout copied | stop; the repo on the T7 is not the one that shipped this runbook; check `git -C /root/nixos log -1` |
| Part 4 step 3, after the two passphrase prompts: `Device /dev/disk/by-partlabel/disk-root-luks does not exist or access denied` | the desktop had the old root mounted; disko wrote the new GPT (`sgdisk -p /dev/nvme0n1` shows both partitions) but the kernel kept the stale partition 2, so its symlink never appeared | Part 4 step 2, then `partprobe /dev/nvme0n1 && udevadm settle`; `ls -l /dev/disk/by-partlabel/` must show both `disk-root-*`; rerun step 3. The passphrase was never used, type the same one |
| `umount: target is busy`, and `fuser` / `lsof` are not on the stick | a desktop process holds a file on it (Nautilus, 2026-09-03) | find it: `for p in /proc/[0-9]*; do ls -l $p/fd 2>/dev/null \| grep -q ssd-1 && echo $p $(cat $p/comm); done`, then `kill <pid>` by number. Not `pkill -f <name>`: it matches the shell running it and kills your own session |
| a build fails with `Cannot build '<hash>-<Something>.deb.drv'`, `curl: (22) <url> 403` | a vendor pulled a pinned download (`Grok_Bot_0.16.0.deb` from downloads.cursor.com, 2026-09-03) | the built package is usually in the vault's cache: `H=$(grep -l '<pkgname>' /vault/nixos-files/nixos-install-cache/*.narinfo \| head -1)`; `P=$(grep ^StorePath $H \| cut -d' ' -f2)`; `nix copy --from file:///vault/nixos-files/nixos-install-cache --to local?root=/mnt --no-check-sigs $P`; rerun, it resumes. Not in the cache: comment out the module's `home.packages` line, rerun, fix the URL later |
| the stick's desktop stops responding, new SSH connections hang at the banner, but `tailscale ping` answers and an existing SSH session stays up | you are compiling on the stick (appendix). It is RAM only; nix builds scratch in `/tmp` (tmpfs), one job per core, RAM fills, no swap, the kernel thrashes instead of killing anything. It can stay like this for hours (2026-09-03: two) | hold the power button, boot the stick, Part 3 if wanted, then Part 4 from step 1 with `--mode mount` in place of step 3 (never destroy: the SSD is fine) and step 5 as written. Everything already on the SSD is reused |
| first boot: passphrase rejected every time | typo at format time | boot the stick and start from Part 4 step 3; nothing is lost, the SSD held nothing |
| first boot: login rejected | password not set | boot the stick, then `cryptsetup open /dev/disk/by-partlabel/disk-root-luks cryptroot`, `mount -o subvol=/@ /dev/mapper/cryptroot /mnt`, and Part 4 step 6 again |
| first boot: no terminal, Mod+T does nothing | the cached generation is missing the store path its niri config symlinks to | Part 5 step 4. The rebuild fixes it; do not chase the symlinks |
| after the rebuild, sops still complains | age key missing or wrong | Part 5 step 8; the public line must match the `.sops.yaml` recipient |
| after Part 6, the passphrase prompt is back | the TPM refused: a PCR moved (firmware update, Secure Boot toggled, the disk in another machine) or the slot was wiped | type the passphrase; `journalctl -b -u systemd-cryptsetup@cryptroot`; re-enrol per Part 6 step 2 with `--wipe-slot=tpm2` first |
| after Part 7 step 4, the firmware will not boot Linux | an unsigned file on the ESP, or the keys were not enrolled | Secure Boot off in setup, boot, `sudo sbctl verify`, `sudo sbctl status`; fix, then step 4 again |
| the passphrase prompt is back after a Secure Boot variable changed (a dbx write, a re-enrolment) or a firmware update | PCR 7 moved; the TPM slot is sealed to the old value | type the passphrase, then Part 7 step 5 again: re-seal and re-take the header. A BIOS password does NOT do this (PCR 1, unsealed) |
| after Part 7, Windows asks for a BitLocker recovery key | PCR 7 changed when our keys were enrolled | the key exported before step 1; enter it once, Windows re-seals |
| Part 5 as root over SSH: `git: command not found`, `efibootmgr: command not found` | root's PATH is only `/run/current-system/sw/bin` | use the full paths in Part 5 step 4 |
| `gh auth login` prints the code, Brave opens, GitHub says "all set", and gh never says "Logged in" | gh waits for its browser command; xdg-open execs Brave, and with Brave not yet running that is the whole browser | quit Brave and gh finishes on its own (the approved code is good for 15 min). Fixed at HEAD by `dev/git.nix`, which hands links to `systemd-run`; the cached generation may predate it |

There is nothing to roll back to on the SSD once Part 4 step 3 has run, and nothing that
needs rolling back: Windows boots from its own disk, every input is on the vault (and
inside the T7's Cryptomator vault), and Part 4 can be repeated from the top.

## The install cache

The HDD and the T7 each carry `nixos-files/nixos-install-cache/`, the system exactly as it
was built on this machine from the commit named inside it (`nixos-version
--configuration-revision` on the installed system says which). Two one-line files beside
it, `SYSTEM` and `FORMAT`, name the store paths. Part 4 step 5 installs from it.

The paths are not written into this document because a system path embeds the git revision
it was built from (`system.configurationRevision`, `base/generations.nix`), so naming one
would change it.

**With no network on the stick**, the format script comes from the cache too, replacing
Part 4 step 3:

```sh
CACHE="file:///vault/nixos-files/nixos-install-cache"
FORMAT=$(cat /vault/nixos-files/nixos-install-cache/FORMAT)
nix copy --from "$CACHE" --no-check-sigs "$(dirname "$(dirname "$FORMAT")")"
"$FORMAT"
```

The cache is a snapshot. After Part 5's rebuild supersedes it, refresh it rather than
deleting it: a stale cache is what makes the next reinstall slow. Refresh it after any
switch worth reinstalling onto, on both drives. The refresh (first run 2026-09-04): only
paths the cache lacks are written, so it takes seconds after a small change.

```sh
C=/mnt/hdd-1/nixos-files/nixos-install-cache
nix copy --to "file://$C?compression=zstd" /run/current-system
readlink -f /run/current-system > "$C/SYSTEM"
F=$(nix build --no-link --print-out-paths ~/nixos#nixosConfigurations.nixos-scepter.config.system.build.destroyFormatMount)
nix copy --to "file://$C?compression=zstd" "$F"
echo "$F/bin/disko-destroy-format-mount" > "$C/FORMAT"
nix path-info --store "file://$C" -r "$(cat "$C/SYSTEM")" | wc -l   # must equal the local closure count
```

Check `nixos-version --configuration-revision` against `git rev-parse HEAD` first, so the
cache names the commit you think it does. Then mirror `nixos-files/` onto the T7 (the
pre-reinstall checklist has the rsync line).

## Appendix: compiling HEAD on the stick

**Do not do this unless neither drive has a usable cache.** Part 4 step 5 exists because this
does not work well on a RAM-only installer: on 2026-09-03 it ran 110 minutes with the
desktop frozen and no progress before being reset. The output goes to the SSD, but the
*build scratch* goes to `/tmp`, which is RAM.

If you must, these three additions are what make it survivable: swap and build scratch on
the SSD, one derivation at a time.

```sh
btrfs filesystem mkswapfile --size 16g /mnt/.install-swap && swapon /mnt/.install-swap
mkdir -p /mnt/.install-tmp
TMPDIR=/mnt/.install-tmp nixos-install --flake /root/nixos#nixos-scepter --root /mnt \
  --no-root-password --no-channel-copy --max-jobs 1 --cores 8
swapoff /mnt/.install-swap && rm /mnt/.install-swap && rm -rf /mnt/.install-tmp
```

Remove both helpers before rebooting. Expect an hour or more and 10 to 15 GB from the
public cache. sops warnings are normal; the age key is not there yet.

## After this

Done. Staged-rollout step 5 (`backlog/2026-08-19_staged-rollout.md`) landed the same night
as the reinstall: TPM2 unlock (Part 6, 22:46) and a boot chain signed with our own keys
(Part 7, 23:46), each verified by a reboot; the dbx written back and the BIOS password set
on 2026-09-04. The record of the chain as it now stands is
`subsystems/security/boot/2026-09-04_secure-boot-chain.md`. Impermanence, the rollout's
last item, was separated out and decided against (`backlog/2026-09-04_impermanence.md`).
`hardware/nixos-scepter.nix` is where the layout lives; the old by-uuid scan is gone with the disk
it described.

What follows the reinstall now is the list in the handoff notes ("What is left, in order"). Two
rules that span it and belong here so a reinstall does not undo them:

- **Secure Boot goes off for the stick (Part 2 step 3) and on again only after Part 7.**
  The firmware keeps the enrolled keys across a disk wipe, so a reinstall runs the shorter
  order at the end of Part 7: restore the signing keys, Part 7 step 4, then Part 6 against
  PCR 7. Each boot step is one reboot with the rescue stick to hand.
- **Every keyslot change on the root re-takes its header** (`rotate-keys root S6`): the
  passphrase roll, TPM2 enrolment, and the re-enrolment after any change to PK, KEK, db or
  dbx. The header goes where the record says: Bitwarden by rule, `nixos-files/drive-boot-keys/`
  on both drives while its uploads are broken (the standing exception until the T7 is
  locked). A header from before any of them restores a disk the current keys cannot open.

## Key-rolling protocol: additions from this reinstall

Rule, from today: **any new encrypted volume or credential a change introduces joins
`rotate-keys` and the Bitwarden inventory in the same commit as the change.** The SSD root
did not, and the gap is closed here. Each line stays a checkbox until it is in both places.

- [x] **In `rotate-keys` since 2026-09-03** (`rotate-keys root`: S4 rolls the root
      passphrase, S6 takes its header; `subsystems/security/key-rotation/`). First run
      2026-09-03 22:19, before any reboot: the record lives inside the disk. The Bitwarden
      half of the two lines below: the passphrase is there; the header sits in
      `drive-boot-keys/` on both drives until Bitwarden's uploads work again (the handoff notes,
      the `drive-boot-keys/` row).
- [x] **Root LUKS passphrase** ("nixos root LUKS passphrase" in Bitwarden, invented at
      Part 4 step 3). Rolled by `rotate-keys root` (S4) on 2026-09-03, same cadence as the
      vault passphrase: `cryptsetup luksChangeKey /dev/disk/by-partlabel/disk-root-luks`,
      new passphrase into Bitwarden, then the header re-take below.
- [x] **Root LUKS header backup**, the treatment the vault header already gets: `rotate-keys
      root S6` (`cryptsetup luksHeaderBackup` on `disk-root-luks`, stamped), the file to
      where the record says, the previous copy shredded. Taken 2026-09-03 after the roll,
      after the TPM enrolment and after the PCR 7 re-bind; on both drives. Re-take it after
      every passphrase or keyslot change; a header backup carries the keyslots of the moment
      it was taken, so an old one restores an old passphrase.
- [ ] **Login password** for `simmeringc` (Part 4 step 6) into Bitwarden; the repo does not
      carry it.
- [x] **TPM2 unlock**, landed 2026-09-03 (Part 6): it adds a keyslot. Enrolling it and
      re-enrolling after firmware or Secure Boot changes stay by-hand steps in Parts 6 and 7
      (one `systemd-cryptenroll` line each); the header re-take that follows is `rotate-keys
      root S6`.
- [x] **Encryption model doc** (`subsystems/storage/2026-08-08_backup-encryption-plan.md`,
      "Encryption model"): add the root SSD as a second LUKS2 volume beside `hdd-1`, with its
      passphrase, header, and unlock path.
- [ ] **Tailnet lock signing key.** It lives in `/var/lib/tailscale/tailscaled.state` on
      the root SSD, so every reinstall kills it and leaves a dead key in the trusted set.
      Part 5 step 12 adds the new one and removes the old; put that pair of commands in the
      reinstall recipe of `rotate-keys`, and confirm the tailnet-lock **disablement
      secrets** are in Bitwarden.
- [ ] **Refresh the install cache** after the rebuild settles, on both the T7 and the HDD.
      Part 4 is only as fast as the cache is current.
- [x] **Key expiry off for the post-reinstall `nixos` node** (step 12). Read live
      2026-09-03 it expired 2027-03-03; disabled 2026-09-04, `Self.KeyExpiry` reads null.
- [ ] **Throwaways from this run**, delete rather than roll: the `nixos-live` and
      `nixos-live2` tailnet nodes and the old `nixos` entry; the Mac's `~/.ssh/nixos-live`
      keypair (`rm ~/.ssh/nixos-live*`).

## Status

- **2026-09-03 04:36; prepared.** disko added to the flake (input `disko`, module in
  `mkHost`), the layout written, the system built without switching. Dry run of the format
  script read; the closure exported to the T7 as a binary cache. Final backups ran that
  night (`ssd1` snapshot `fedc1942`; `hdd1` and the log archive in the run log), then the
  full key roll.
- **2026-09-03 15:06; first attempt at the wipe failed.** `luksFormat` reported
  `disk-root-luks does not exist or access denied`. The stick's desktop had auto-mounted
  the old ext4 root at `/run/media/nixos/ssd-1`; disko wrote the new GPT but the kernel
  kept the stale partition 2, so the symlink never appeared. Nautilus held the mount and
  `fuser` is not on the stick. Fixed from the Mac over Tailscale: holder found through
  `/proc`, killed by PID, `umount`, `partprobe`. The symlink appeared at 16:13 and the wipe
  rerun clean (LUKS2, argon2id, one keyslot, `@` `@nix` `@home` under `/mnt`). Windows disk
  and vault untouched throughout. Now Part 4 step 2 and two failure-table rows.
- **2026-09-03 16:25; a vendor 403.** `Grok_Bot_0.16.0.deb` gone from downloads.cursor.com,
  confirmed from two networks. The built package was copied out of the T7 cache and the
  install resumed. Other pinned vendor URLs (claude-desktop, grok-linux-x64) answered 200.
  Now a failure-table row.
- **2026-09-03 16:30 to 18:20; compiling on the stick failed.** 110 minutes, desktop
  frozen, sshd refusing new connections from about 16:45, the process alive but not
  progressing past the `bwrap` wrappers. Cause: build scratch in the stick's RAM with no
  swap, one job per core. Hard reset at 18:20. **This is why Part 4 installs from the cache
  and compiling moved to the appendix.** An earlier note in this file had argued the
  opposite on the grounds that "the installer builds onto the new disk, not into memory":
  true of outputs, false of scratch.
- **2026-09-03 18:33 to 18:40; the install that worked.** Stick rebooted, rejoined the
  tailnet as `nixos-live2`, `udisks2` stopped before anything touched the SSD. `cryptroot`
  opened at 18:39, `--mode mount` brought up the four mounts, the cache copy needed only 58
  paths (the rest were already on the SSD), and `nixos-install --system` finished at 18:40.
  **20 seconds from passphrase to `installation finished!`, 24 GiB of RAM free throughout.**
  Boot entry verified: Generation 1, kernel 6.18.42, kernel and initrd on the ESP, initrd
  referencing `disk-root-luks`.
- **2026-09-03 18:46; closed out.** Login password set (yescrypt), `umount -R /mnt`,
  `cryptsetup close cryptroot`, SSD showing only `disk-root-ESP` and `disk-root-luks`.
- **2026-09-03 19:00; first boot.** LUKS prompt accepted, login fine, but niri came up with
  no keybinds and no terminal: the cached generation's `~/.config/niri/config.kdl` symlinks
  to an `hm_config.kdl` store path the cache does not carry (same for voxtype and
  quickshell). Worked around with `niri msg action spawn -- ghostty`. Confirmed **Tailscale
  SSH grants root under the default ACL**, so the Mac drove the rest as root. Boot order
  needed no change: systemd-boot had already put Windows first, and this file's old example
  named a `0003` the firmware does not have, so the command was rejected and changed
  nothing. Both now in Part 5.
- **2026-09-03 19:20; rebuild to HEAD started.** T7 mounted by hand, repo copied to
  `~/nixos` at `d1840b9` clean, `nixos-rebuild switch` detached under `nohup`, 77 GiB of
  swap behind it. Age key and `gh auth login` deliberately deferred; neither blocks the
  rebuild. Part 5 reordered to match.
- **2026-09-03 21:00; this file rewritten** into the order that worked, superseded
  reasoning removed.
- **2026-09-03 20:30; the fresh home.** Rebuild done, session restarted, and the desktop
  showed what the repo had never declared: voxtype without its speech model (app cache;
  `voxtype setup --download --model parakeet-tdt-0.6b-v3`, which also writes through the
  config symlink into the repo, revert that), Dolphin with every panel open, the bar opaque
  with the lanes in the centre. The Dolphin panel set and default view are now seeded from
  the repo (`storage/file-manager/dolphin/`), the bar's transparency and left cluster are
  sync services (`desktop/niri/noctalia-bar-background.nix`, `noctalia-bar-order.nix`).
  Lanes and the age key remain by hand.
- **2026-09-03 21:00; second pass on the fresh home.** Clipboard history was empty
  (Noctalia's recorder is off by default; declared on in `niri-clipboard.nix`), the bar
  still carried a tint (blur-behind, off in `noctalia-bar-background.nix`), and the speech
  model is now fetched by the rebuild (`voxtype.nix`) instead of by hand. Every niri start
  opens one workspace with one lane (`niri-desktops/fresh-session.nix`). Nothing in this
  list needs a manual step on the next reinstall.
- **2026-09-03 21:15; log archive back on**, at `~/nixos-logs` on the SSD (module
  default and host), since the vault is opened by hand now. Automatic; no reinstall step.
- **2026-09-03 22:46; TPM2 unlock live** (Part 6). Root passphrase rolled at 22:19,
  TPM keyslot enrolled against PCRs 0+2+7, header re-taken and placed on both drives,
  reboot opened the root in two seconds with no prompt. Part 4 step 2 and Part 5 step 2
  still describe the prompt: it remains the fallback, and the first boot of a reinstall
  asks for it until Part 6 is repeated.
- **2026-09-04 00:55; secrets were missing at every boot.** The vault asked for its
  passphrase because `/run/secrets/vault/keyfile` did not exist: the activation script
  runs in the initrd, before `/home` is mounted, so sops could not read the age key and
  installed nothing; only a later switch re-ran activation with `/home` present. Every
  boot since the reinstall had been like that. `security/sops.nix` now marks `/home` as
  needed for boot. Proven at the next reboot, 2026-09-04: `/run/secrets` populated with
  no switch first, the vault keyfile in place (commit `046a022` struck the checkpoint).
- **2026-09-03 23:46; Secure Boot live** (Part 7). Keys made and backed up to both
  drives, every generation signed, the MSI firmware put in Setup Mode by deleting all
  variables (the only way it offered; no Image Execution Policy option), our keys and
  Microsoft's enrolled, Secure Boot on. TPM re-bound to PCR 7, header re-taken. At the
  next boot the unsigned stick was refused at F11 and the root opened in 3.5 s with no
  prompt. Staged-rollout step 5 is complete. The dbx was empty at this point; written back
  2026-09-04 00:50 (Part 7 step 7).
- **2026-09-03 21:20; orange pointer.** Two colour-pipeline state files were never in
  the repo (`srgb-clamp-mode`, `warm-layer`); without them the pointer was warmed twice.
  Seeded and declared (`niri-srgb-clamp.nix`, host `warmLayer.outputDefaults`). Automatic.
