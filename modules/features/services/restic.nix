# The whole backup layer: restic snapshots to Backblaze B2, client-side encrypted,
# plus a monthly deep verify that re-downloads a sample so the backup proves it
# restores. Three repositories in one bucket: documents hourly, home nightly, and the
# media library daily once the vault exists. Credentials come from security/sops.nix.
# Design and phasing: subsystems/backups/2026-08-08_backup-encryption-plan.md.
#
# This is the ONLY backup tool, deliberately. Both single-tool alternatives and the
# two-tool split were weighed on measurements from this machine; do not add a second
# tool without reading the plan's alternatives section first.
#
# Two policies here that look like mistakes and are not, documented again at each site:
#   1. The home job takes EVERYTHING under /home. No exclude list, no --exclude-caches.
#      What keeps that from swallowing the 4 TB library is that ~/media is a symlink,
#      not a mount, because restic stores symlinks rather than following them.
#   2. The library repo is NEVER pruned. Empty pruneOpts, so no forget command is
#      emitted at all. That is what makes it an archive.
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

      # A separate repository per job, so the hourly documents run can never fight the
      # nightly home run (or its exclusive prune lock) for a shared repo. Cost:
      # Documents data is stored twice. Accepted: it is the smallest data here, and the
      # second copy is redundancy, not waste.
      #
      # Two BUCKETS, split by retention rather than by tier or by disk. The Tier 1
      # bucket must permit deletion, because prune hides objects and a lifecycle rule
      # has to reap them. The library bucket must not, ever. Keeping them apart means
      # "nothing is deleted from the archive" is enforced by the bucket having no
      # lifecycle rule and its key having no delete capability, rather than by a
      # prefix-scoped rule whose typo would eat the archive silently.
      # Each bucket therefore has its own scoped key, hence its own sops env file.
      jobs = {
        # The high-churn, high-value slice: deep hourly history, kept for months.
        documents = {
          bucket = cfg.bucket;
          envSecret = "restic/b2-env";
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
          verifySubset = "10%";
        };

        # The whole home directory, nightly, with nothing skipped. 02:30 is deliberate:
        # Immich dumps its database at 02:00 (services/immich.nix), so each snapshot
        # carries a fresh dump next to the photo originals. A VM image or database
        # written to during the run is captured torn, which is the normal cost of a
        # live filesystem backup and is why the Immich dump is scheduled rather than
        # relied upon from the running database.
        home = {
          bucket = cfg.bucket;
          envSecret = "restic/b2-env";
          paths = [
            "/home/simmeringc"
            "/srv/immich" # empty today; covered from day one so photos are backed up the moment Immich is populated
          ];
          # Empty on purpose: the whole home directory is backed up, with nothing
          # skipped. `/home` holds this one account, so the path above already means
          # everything under it. Steam's 36 GB of game installs and the 4.7 GB of
          # speech models are included knowing they are free to re-download; the
          # operator chose completeness over a smaller repo, and the difference is
          # roughly $0.25/month. Do not reintroduce entries here as a tidy-up.
          #
          # The one thing that keeps this from meaning "and the 4 TB media vault too"
          # is that `~/media` is a SYMLINK into /vault, and restic stores a symlink
          # rather than following it. That is now the only guard, so converting it to
          # a bind mount would silently push the entire library into this repo and
          # bill it twice. See subsystems/backups/2026-08-16_media-vault-plan.md.
          exclude = [ ];
          timer = "02:30";
          prune = [
            "--keep-daily 7"
            "--keep-weekly 4"
            "--keep-monthly 12"
          ];
          verifyOnCalendar = "*-*-01 04:00:00";
          verifySubset = "10%";
        };
      }
      # The media vault, once it exists (M2 of the vault plan sets libraryPath).
      # Inert until then, because restic errors on a path that is not there and the
      # vault is not built yet.
      // lib.optionalAttrs (cfg.libraryPath != null) {
        library = {
          # Its own bucket and its own key: see the two-buckets note above.
          bucket = cfg.libraryBucket;
          envSecret = "restic/b2-env-library";
          paths = [ cfg.libraryPath ];
          exclude = [ ];
          # Daily, not weekly. The library is write-once, so a run with nothing new
          # is a cheap stat pass over restic's cache; the cost of weekly would be a
          # seven-day window in which a newly added file exists in exactly one place.
          timer = "03:30";

          # EMPTY, AND IT MUST STAY EMPTY. An empty pruneOpts makes the nixpkgs
          # module emit no `forget` command at all (it guards on the list length),
          # which is what makes this repo an append-only archive rather than a
          # rolling backup. Adding "sensible retention" here would start deleting
          # the only versioned copy of files whose local original may be long gone,
          # and the damage would not surface for years. This is the single most
          # dangerous line in the file to tidy up.
          prune = [ ];

          # 1/12 rather than a percentage: a rotating twelfth each month covers the
          # whole repo across a year without pulling ~300 GB in one night.
          verifyOnCalendar = "*-*-22 04:00:00";
          verifySubset = "1/12";
        };
      };
    in
    {
      options.my.services.restic = {
        enable = lib.mkEnableOption "restic backups to Backblaze B2 (documents hourly, home nightly, media library daily, monthly verify)";

        bucket = lib.mkOption {
          type = lib.types.str;
          default = "simmeringc-restic";
          description = ''
            B2 bucket holding the Tier 1 repositories (`documents` and `home`, one repo
            path each). Must match the bucket the sops `restic/b2-env` key is scoped to.

            This bucket carries a `daysFromHidingToDeleting` lifecycle rule, because
            prune hides objects and something has to reap them. That is exactly why the
            library does not live here.
          '';
        };

        libraryBucket = lib.mkOption {
          type = lib.types.str;
          default = "simmeringc-library";
          description = ''
            B2 bucket holding the `library` repository, scoped to the sops
            `restic/b2-env-library` key. Separate from `bucket` on purpose: this one has
            NO lifecycle deletion rule and a delete-less key, so nothing can ever be
            removed from the archive. Splitting by bucket rather than by name prefix
            makes that a property of the storage instead of a config field a typo could
            turn against the archive.
          '';
        };

        libraryPath = lib.mkOption {
          type = lib.types.nullOr lib.types.path;
          default = null;
          example = "/vault";
          description = ''
            Mount point of the media vault, which adds a third repository holding the
            finished-file library. Null until the vault exists (M2 of
            subsystems/backups/2026-08-16_media-vault-plan.md); restic fails a job whose
            path is absent, so this stays unset rather than pointing at nothing.

            That repository is never pruned. It is the archive, so every snapshot is
            kept forever and a file deleted locally stays recoverable indefinitely.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        # Decrypted by security/sops.nix at activation. Owner defaults to root (what
        # the backup units run as); backrest.nix chowns them to the user when enabled,
        # which root units read regardless.
        # One repo password across all three repos; separate B2 credentials per bucket,
        # because each bucket has its own scoped key. Declared from the job set so the
        # library env file is only required when the library job actually exists.
        sops.secrets = {
          "restic/password" = { };
        }
        // lib.genAttrs (lib.unique (lib.mapAttrsToList (_: job: job.envSecret) jobs)) (_: { });

        services.restic.backups = lib.mapAttrs (name: job: {
          repository = "b2:${job.bucket}:${name}";
          passwordFile = config.sops.secrets."restic/password".path;
          environmentFile = config.sops.secrets.${job.envSecret}.path;
          # Creates the repo on first run, so first enable needs no manual `restic init`.
          initialize = true;

          inherit (job) paths exclude;
          # No extraBackupArgs, and specifically no `--exclude-caches`: it silently
          # drops any directory a tool has marked with CACHEDIR.TAG, which is an
          # exclusion mechanism by another name and contradicts the empty exclude
          # lists above. Completeness is the policy here; leave this off.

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

        # Monthly deep verify per job: restic check re-downloads a slice of the repo and
        # cryptographically verifies it. This is what turns "we have backups" into "we
        # have restores". Separate from the nixpkgs module's runCheck, which would run
        # after every backup (too much egress for a nightly).
        #
        # Bucket and credentials come from the job, not from cfg: the library lives in a
        # different bucket behind a different key, and a hardcoded one here would point
        # its verify at a repo that does not exist.
        systemd.services = lib.mapAttrs' (
          name: job:
          lib.nameValuePair "restic-verify-${name}" {
            description = "restic deep verify (read-data subset) of the ${name} repo";
            serviceConfig = {
              Type = "oneshot";
              EnvironmentFile = config.sops.secrets.${job.envSecret}.path;
              # restic keeps a local metadata cache; give the unit a managed one so
              # verify runs do not re-download indexes every month.
              CacheDirectory = "restic-verify-${name}";
            };
            environment = {
              RESTIC_REPOSITORY = "b2:${job.bucket}:${name}";
              RESTIC_PASSWORD_FILE = config.sops.secrets."restic/password".path;
              RESTIC_CACHE_DIR = "/var/cache/restic-verify-${name}";
            };
            script = "${pkgs.restic}/bin/restic check --read-data-subset=${job.verifySubset}";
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
