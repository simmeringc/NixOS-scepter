# The media vault: the 4 TB WD Blue as LUKS2 + btrfs, mounted at /vault.
#
# Design, hardware constraints and phasing: subsystems/backups/2026-08-16_media-vault-plan.md.
# This module is that plan's M2. M1 (the destructive format) was done by hand on 2026-08-17
# and is not reproducible from here by design: nothing in this repo should be able to
# reformat a disk holding terabytes as a side effect of a rebuild.
#
# WHY THIS DISK IS ENCRYPTED AT ALL. This is a dual-boot machine and NTFS is the one
# filesystem the other side reads natively. security/hidden-disks.nix already stops this
# desktop reaching the Windows disk; nothing stopped Windows reaching this one. LUKS is the
# missing reciprocal, and it is total, because Windows ships no LUKS driver.
#
# `fileSystems.<name>.encrypted` IS THE OPTION THAT LOOKS CORRECT AND IS NOT. It maps onto
# boot.initrd.luks.devices (nixpkgs nixos/modules/tasks/encrypted-devices.nix), so it is an
# initrd mechanism: it would pull the unlock into stage 1, stall or fail boot when the disk
# is absent, and it cannot read a sops secret because sops decrypts long after initrd.
# Written down because the option name is a trap for exactly this use case. The right shape
# is a crypttab entry plus a plain fileSystems entry, which is what is below.
#
# THE DEVICE-MAPPER NAME IS `vault`, NOT `hdd-1`, AND THAT IS DELIBERATE. systemd escapes a
# dash in an instance name, so a mapper called `hdd-1` produces the unit
# `systemd-cryptsetup@hdd\x2d1.service`, and that escape then has to survive being written
# into fstab and parsed back out by systemd-fstab-generator. The mapper name is invisible
# plumbing; the name the operator actually sees is the FILESYSTEM LABEL, which is `hdd-1`
# and appears in Dolphin's sidebar. Do not "fix" this to match.
#
# EVERYTHING REFERENCES UUIDs, NEVER /dev/sda. Kernel names are enumeration order, and
# /dev/sdb is a removable disk. This one matters more here than anywhere else in the config.
{
  flake.modules.nixos.media-vault =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.services.mediaVault;
      unit = "systemd-cryptsetup@${cfg.mapperName}.service";
    in
    {
      options.my.services.mediaVault = {
        enable = lib.mkEnableOption ''
          the LUKS2 + btrfs media vault, unlocked by a sops keyfile and mounted on first
          access. Requires the disk to have been formatted already (M1 of the vault plan);
          this module only declares how an existing one is opened and mounted
        '';

        luksUuid = lib.mkOption {
          type = lib.types.str;
          example = "9ff8a400-a1ad-46c2-b363-5150138cb870";
          description = ''
            UUID of the LUKS2 *container* (the partition, `crypto_LUKS` in lsblk). This is
            NOT the btrfs UUID inside it; the two are easy to confuse because `lsblk` prints
            both when walking the tree. Read it with `lsblk -no UUID,FSTYPE /dev/<part>`.
          '';
        };

        fsUuid = lib.mkOption {
          type = lib.types.str;
          example = "da33c43d-0dfe-427f-9a67-21be85f7a972";
          description = ''
            UUID of the btrfs filesystem *inside* the container. Only readable while the
            container is open. Used for nothing but documentation and a sanity check: the
            mount goes through /dev/mapper, because the filesystem does not exist as far as
            the kernel is concerned until the container is unlocked.
          '';
        };

        mountPoint = lib.mkOption {
          type = lib.types.str;
          default = "/vault";
          description = ''
            Where the library appears. There is deliberately NO symlink into the home
            directory: the old plan wanted `~/media -> /vault` for convenience, and it came
            with a standing hazard, because making it a bind mount instead of a symlink
            would push 4 TB into the `ssd1` restic repo silently and bill it twice. The
            drive is reached from this path or from Dolphin's sidebar, so the trap is simply
            not built.
          '';
        };

        subvolume = lib.mkOption {
          type = lib.types.str;
          default = "@vault";
          description = ''
            btrfs subvolume mounted at `mountPoint`. A subvolume rather than the filesystem
            root so snapshots are possible later without restructuring.
          '';
        };

        mapperName = lib.mkOption {
          type = lib.types.str;
          default = "vault";
          description = ''
            Name of the opened device-mapper node, i.e. /dev/mapper/<this>. Keep it free of
            dashes: systemd escapes them in instance names and the escaped form then has to
            round-trip through fstab. See the header.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        # Slot 1 of the LUKS header. Slot 0 is a passphrase held in Bitwarden, which is what
        # opens the disk on any other Linux machine; this keyfile is what makes the mount
        # silent here. Root-only, like every other backup secret (see restic.nix).
        #
        # Adding this key to the header is a ONE-TIME MANUAL STEP, not something a rebuild
        # does: `cryptsetup luksAddKey` needs an existing passphrase, which only the operator
        # has. If the key is not in the header, the mount below fails and the disk still
        # opens with the passphrase.
        sops.secrets."vault/keyfile" = { };

        # NixOS has no first-class option for a non-initrd crypttab (checked against the
        # option set, not assumed), so this is written directly. `noauto` keeps the unlock
        # off the boot path; the mount below pulls it in on demand via x-systemd.requires.
        environment.etc.crypttab.text = ''
          ${cfg.mapperName} UUID=${cfg.luksUuid} ${config.sops.secrets."vault/keyfile".path} luks,noauto,nofail
        '';

        # Hide the LOCKED container from file managers, so the sidebar offers exactly one
        # entry for this disk instead of two identically-named ones.
        #
        # Both layers carry the label `hdd-1`: the LUKS container got it from luksFormat
        # and the btrfs filesystem from mkfs. Dolphin therefore listed `hdd-1` twice, which
        # is not merely untidy. Clicking the locked one makes udisks prompt for the
        # passphrase and mount the SAME disk a second time under /run/media, beside the
        # systemd mount at ${cfg.mountPoint} — two doors into one room, with different
        # mount options, and no way to tell them apart in the UI.
        #
        # Matched on the LUKS container's own filesystem UUID, which is a different value
        # from the btrfs UUID inside it, so the unlocked volume stays visible and clickable.
        # Never widen this to ID_FS_TYPE=="crypto_LUKS" alone: that would hide every
        # encrypted volume ever attached to this machine, including ones we want offered.
        #
        # UDISKS_IGNORE is a udisks2 presentation flag ONLY. systemd-cryptsetup opens the
        # device by UUID and never consults udisks, so the automatic unlock is untouched.
        # Companion to security/hidden-disks.nix, which does the same thing per whole disk
        # by serial; this is per partition, and lives here because the UUID it needs is
        # already declared above.
        services.udev.extraRules = ''
          SUBSYSTEM=="block", ENV{ID_FS_UUID}=="${cfg.luksUuid}", ENV{ID_FS_TYPE}=="crypto_LUKS", ENV{UDISKS_IGNORE}="1"
        '';

        fileSystems.${cfg.mountPoint} = {
          device = "/dev/mapper/${cfg.mapperName}";
          fsType = "btrfs";
          options = [
            "subvol=${cfg.subvolume}"

            # Mount on first access rather than at boot, so a spinning archive disk stays
            # asleep until something actually reads it. `noauto` is what keeps it off the
            # boot path; `x-systemd.automount` is what makes the path exist anyway.
            "noauto"
            "x-systemd.automount"

            # THIS LINE IS WHAT MAKES THE UNLOCK HAPPEN. Without it, touching the mount
            # point waits for /dev/mapper/${cfg.mapperName} to appear and nothing ever
            # creates it, because the crypttab entry is `noauto`. systemd.mount(5) turns
            # this into Requires= plus After= on that unit.
            "x-systemd.requires=${unit}"

            # An absent disk must never block or delay boot. Non-negotiable for something
            # meant to be unpluggable, and the reason the M2 verification is two reboots:
            # one with the disk attached, one without. The detached boot is the one that
            # catches a missing nofail.
            "nofail"
            "x-systemd.device-timeout=10s"

            # The policy security/udisks-mounts.nix applies to every other data disk.
            # Restated explicitly because a fileSystems entry does not pass through udisks
            # and would otherwise mount executable.
            "noexec"
            "nosuid"
            "nodev"

            # Every read would otherwise cause a metadata write, which on an SMR disk is a
            # real cost for no benefit on a write-once archive.
            "noatime"
          ];
        };

        # Monthly scrub, scoped to this filesystem. This is what turns btrfs checksums into
        # knowledge: single-device btrfs can DETECT corruption but not repair it, so the
        # repair loop is "scrub names the bad file, restore that one file from the hdd1
        # repo". A scrub that finds nothing is the report.
        #
        # Scoped rather than left to the default of "every btrfs filesystem", because the
        # root disk is ext4 today and will be btrfs after the Phase 3 reinstall, at which
        # point an unscoped default would silently start scrubbing it on this schedule too.
        services.btrfs.autoScrub = {
          enable = true;
          interval = "monthly";
          fileSystems = [ cfg.mountPoint ];
        };

        # Neither is installed by the crypttab or scrub machinery, and both are wanted by
        # hand: cryptsetup for header backups and key rotation, btrfs-progs for reading what
        # a scrub found.
        environment.systemPackages = [
          pkgs.cryptsetup
          pkgs.btrfs-progs
        ];
      };
    };
}
