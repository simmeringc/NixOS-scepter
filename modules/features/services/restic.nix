# Tier 1 backup: restic snapshots of the precious data (documents hourly, full home
# nightly) to Backblaze B2, client-side encrypted, plus a monthly deep verify that
# re-downloads a sample so the backup proves it restores. Credentials come from
# security/sops.nix. Design and phasing: subsystems/backups/2026-08-08_backup-encryption-plan.md.
# The bulk-media tier is deliberately NOT here (rclone-media.nix); restic only ever
# sees what is really on local disk.
{
  flake.modules.nixos.restic =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.services.restic;

      # One bucket, but a separate repository path per job, so the hourly documents
      # run can never fight the nightly home run (or its exclusive prune lock) for a
      # shared repo. Cost: Documents data is stored twice. Accepted: it is the
      # smallest data here, and the second copy is redundancy, not waste.
      jobs = {
        # The high-churn, high-value slice: deep hourly history, kept for months.
        documents = {
          paths = [
            "/home/simmeringc/Documents"
            "/home/simmeringc/Desktop"
          ];
          exclude = [ ];
          timer = "hourly";
          prune = [
            "--keep-hourly 48"
            "--keep-daily 90"
            "--keep-monthly 24"
          ];
          # Monthly deep verify on the 15th (home checks on the 1st; staggered so the
          # two verify downloads never run the same night).
          verifyOnCalendar = "*-*-15 04:00:00";
        };

        # Everything else worth keeping, nightly. 02:30 is deliberate: Immich dumps
        # its database at 02:00 (services/immich.nix), so each snapshot carries a
        # fresh dump next to the photo originals.
        home = {
          paths = [
            "/home/simmeringc"
            "/srv/immich" # empty today; covered from day one so photos are backed up the moment Immich is populated
          ];
          exclude = [
            # The rclone cloud mount. Load-bearing: backing it up would download the
            # entire media bucket just to re-upload it to the same datacenter. Never
            # remove this line while rclone-media.nix exists.
            "/home/simmeringc/media"
            # Rebuildable or transient local state; excluding it keeps snapshots
            # small and restores clean.
            "/home/simmeringc/.cache" # includes the rclone VFS cache
            "/home/simmeringc/Downloads"
            "/home/simmeringc/.local/share/Trash"
            "/home/simmeringc/.local/share/containers" # podman image/layer store
            "/home/simmeringc/.local/share/libvirt" # VM disk images
            "/home/simmeringc/.npm"
            "**/node_modules"
            "**/.direnv"
          ];
          timer = "02:30";
          prune = [
            "--keep-daily 7"
            "--keep-weekly 4"
            "--keep-monthly 12"
          ];
          verifyOnCalendar = "*-*-01 04:00:00";
        };
      };
    in
    {
      options.my.services.restic = {
        enable = lib.mkEnableOption "restic Tier 1 backups to Backblaze B2 (documents hourly, home nightly, monthly verify)";

        bucket = lib.mkOption {
          type = lib.types.str;
          default = "simmeringc-restic";
          description = "B2 bucket holding the restic repositories (one repo path per job inside it). Must match the bucket the sops b2-env key is scoped to.";
        };
      };

      config = lib.mkIf cfg.enable {
        # Decrypted by security/sops.nix at activation. Owner defaults to root (what
        # the backup units run as); backrest.nix chowns them to the user when enabled,
        # which root units read regardless.
        sops.secrets."restic/password" = { };
        sops.secrets."restic/b2-env" = { };

        services.restic.backups = lib.mapAttrs (name: job: {
          repository = "b2:${cfg.bucket}:${name}";
          passwordFile = config.sops.secrets."restic/password".path;
          environmentFile = config.sops.secrets."restic/b2-env".path;
          # Creates the repo on first run, so first enable needs no manual `restic init`.
          initialize = true;

          inherit (job) paths exclude;
          # --exclude-caches honors CACHEDIR.TAG markers tools drop in build/cache dirs.
          extraBackupArgs = [ "--exclude-caches" ];

          timerConfig = {
            OnCalendar = job.timer;
            # Persistent catches up a run missed while powered off; the delay keeps
            # the two jobs from starting the same second at boot.
            Persistent = true;
            RandomizedDelaySec = "10m";
          };

          # Retention enforced after each run; prune actually deletes unreferenced
          # data. This is the policy that ages snapshots out, so changing it changes
          # what is recoverable.
          pruneOpts = job.prune;
        }) jobs;

        # Monthly deep verify per job: restic check re-downloads a rotating 10% slice
        # and cryptographically verifies it. This is what turns "we have backups"
        # into "we have restores". Separate from the nixpkgs module's runCheck, which
        # would run after every backup (too much egress for a nightly).
        systemd.services = lib.mapAttrs' (
          name: _job:
          lib.nameValuePair "restic-verify-${name}" {
            description = "restic deep verify (read-data subset) of the ${name} repo";
            serviceConfig = {
              Type = "oneshot";
              EnvironmentFile = config.sops.secrets."restic/b2-env".path;
              # restic keeps a local metadata cache; give the unit a managed one so
              # verify runs do not re-download indexes every month.
              CacheDirectory = "restic-verify-${name}";
            };
            environment = {
              RESTIC_REPOSITORY = "b2:${cfg.bucket}:${name}";
              RESTIC_PASSWORD_FILE = config.sops.secrets."restic/password".path;
              RESTIC_CACHE_DIR = "/var/cache/restic-verify-${name}";
            };
            script = "${pkgs.restic}/bin/restic check --read-data-subset=10%";
          }
        ) jobs;

        systemd.timers = lib.mapAttrs' (
          name: job:
          lib.nameValuePair "restic-verify-${name}" {
            description = "monthly restic deep verify of the ${name} repo";
            wantedBy = [ "timers.target" ];
            timerConfig = {
              OnCalendar = job.verifyOnCalendar;
              Persistent = true;
            };
          }
        ) jobs;
      };
    };
}
