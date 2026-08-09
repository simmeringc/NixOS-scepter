# Tier 2 bulk media: the B2 media bucket, rclone-crypt encrypted, mounted at ~/media.
# Cloud-first by design: the bucket IS the primary copy and this mount is a window
# into it (files stream on open, recently-used ones are cached locally). Safety for
# this tier is B2 versioning + the offline SSD ciphertext copy, NOT restic; restic.nix
# excludes ~/media, and that exclusion is load-bearing. Cross-layer feature (§5.3):
# nixos side decrypts the rclone config for the user, homeManager side runs the mount
# as a user service. See docs/backup-encryption-plan_08-08-26.md.
{
  flake.modules.nixos.rclone-media =
    { config, lib, ... }:
    let
      cfg = config.my.services.rcloneMedia;
    in
    {
      options.my.services.rcloneMedia = {
        enable = lib.mkEnableOption "rclone crypt mount of the B2 media bucket at ~/media (Tier 2, cloud-first)";

        cacheMaxSize = lib.mkOption {
          type = lib.types.str;
          default = "50G";
          description = "Upper bound for the local VFS cache of recently-used media (LRU, lives under ~/.cache/rclone, which restic excludes).";
        };
      };

      config = lib.mkIf cfg.enable {
        # The full rclone.conf (B2 key + obscured crypt passwords), decrypted to
        # /run/secrets/rclone/config. Owned by the user because the mount runs as a
        # user service, not root.
        sops.secrets."rclone/config".owner = "simmeringc";
      };
    };

  flake.modules.homeManager.rclone-media =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    # `or false` so the standalone homeConfigurations output (§5.4), whose osConfig
    # stub only defines my.roles, still evaluates.
    lib.mkIf (osConfig.my.services.rcloneMedia.enable or false) {
      # The CLI in PATH too: `rclone` for manual ops (the SSD ciphertext sync, Phase 2
      # migration) with --config /run/secrets/rclone/config.
      home.packages = [ pkgs.rclone ];

      systemd.user.services.rclone-media = {
        Unit = {
          Description = "rclone crypt mount of the B2 media bucket at ~/media";
          # No network-online dependency on purpose: user sessions have no reliable
          # network target, so the unit just retries until the network is there.
        };
        Service = {
          # rclone signals readiness via sd_notify once the mount is live.
          Type = "notify";
          # fusermount3 is a setuid wrapper; rclone execs it from PATH, so PATH must
          # include /run/wrappers/bin or unmounting breaks.
          Environment = [ "PATH=/run/wrappers/bin:/run/current-system/sw/bin" ];
          ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p %h/media";
          # vfs-cache-mode full: opened files are fetched into a local LRU cache, so
          # seeking in video is smooth and repeat opens are free; writes upload in the
          # background. dir-cache-time keeps browsing instant between changes.
          ExecStart = lib.concatStringsSep " " [
            "${pkgs.rclone}/bin/rclone mount media: %h/media"
            "--config /run/secrets/rclone/config"
            "--vfs-cache-mode full"
            "--vfs-cache-max-size ${osConfig.my.services.rcloneMedia.cacheMaxSize}"
            "--vfs-cache-max-age 720h"
            "--dir-cache-time 24h"
          ];
          ExecStop = "/run/wrappers/bin/fusermount3 -u %h/media";
          Restart = "on-failure";
          RestartSec = 10;
        };
        Install.WantedBy = [ "default.target" ];
      };
    };
}
