# Key rotation: `rotate-keys` rolls every credential this machine holds in one run
# (age key, restic password, B2 bucket and master keys, vault passphrase and keyfile,
# root SSD passphrase, both header backups), records each value into a file only the
# operator reads, prints no secret, and commits the re-encrypted secrets.
#
# The B2 steps are DORMANT, not deleted: B2 was drained on 2026-09-15, and `B2_REPOS`
# below is empty whenever `my.services.restic.enable` is false, which skips S2, S3 and
# S7's repository check. Everything the tool still rolls (age key, vault, root SSD,
# headers) works unchanged. The procedure
# and its history: subsystems/security/key-rotation/. Cross-layer in the sense that it
# reads the vault, restic and initrd LUKS options for the values it needs, so a renamed
# bucket, a moved vault or a renamed root container needs no edit here.
{
  flake.modules.nixos.key-rotation =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.security.keyRotation;
      vault = config.my.services.mediaVault;
      restic = config.my.services.restic;
      # The encrypted root, when the host has one: the initrd's LUKS entry named by
      # hardware/nixos-scepter.nix (disko). Empty on a host without it, and the tool skips the
      # root steps on an empty value rather than guessing a device.
      rootLuks = config.boot.initrd.luks.devices.cryptroot.device or "";
      rotateKeys = pkgs.writeShellApplication {
        name = "rotate-keys";
        runtimeInputs = [
          pkgs.age
          pkgs.sops
          pkgs.restic
          pkgs.backblaze-b2
          pkgs.openssl
          pkgs.jq
          pkgs.python3
          pkgs.git
          pkgs.cryptsetup
          pkgs.util-linux
          pkgs.coreutils
          pkgs.gnused
          pkgs.gnugrep
          pkgs.gawk
        ];
        text = ''
          export VAULT_UUID=${vault.luksUuid}
          export VAULT_MAPPER=${vault.mapperName}
          export VAULT_MOUNT=${vault.mountPoint}
          export B2_ENDPOINT=${restic.s3Endpoint}
          # Empty while restic is off, and that empty value is what switches off every step
          # that talks to a repository: S2, S3, and S7's verification. B2 was drained on
          # 2026-09-15 and both buckets deleted, so those repositories do not exist. S7 is
          # the one that matters, because it runs whatever range was asked for: ungated, it
          # fails a run that never touched B2, AFTER that run has already rolled its
          # credentials, leaving new keys on the disks and nothing committed. Re-enabling
          # restic restores all three steps unchanged, so reactivation stays one switch.
          export B2_REPOS=${lib.escapeShellArg (
            lib.optionalString restic.enable "ssd1:${restic.ssd1Bucket} hdd1:${restic.hdd1Bucket}"
          )}
          export NIXOS_HOST=${config.networking.hostName}
          export ROOT_DEV=${lib.escapeShellArg rootLuks}
          export ROOT_LABEL=root-ssd
          export SYNC_TARGETS=${lib.escapeShellArg (lib.concatStringsSep "\n" cfg.syncTargets)}
        ''
        + builtins.readFile ./rotate-keys.sh;
      };
    in
    {
      options.my.security.keyRotation = {
        enable = lib.mkEnableOption "the rotate-keys command";

        # After committing the re-encrypted secrets, rotate-keys pushes and then
        # fast-forwards each of these checkouts, so every copy of the repo carries the
        # new age recipient. Without it the drives keep a secrets.yaml only the OLD age
        # key can open, which is the copy a rebuild-from-backup would reach for. A
        # target that is missing (drive not mounted, vault locked) is reported and
        # skipped, never treated as a failure: the rotation itself is already done.
        # Joined with newlines, not spaces: a removable drive's mount point can contain
        # one (/run/media/<user>/T7 Shield/...).
        syncTargets = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          example = [ "/mnt/hdd-1/nixos-files/nixos" ];
          description = "Repository checkouts to fast-forward after the secrets commit is pushed.";
        };
      };
      config = lib.mkIf cfg.enable {
        environment.systemPackages = [ rotateKeys ];
      };
    };
}
