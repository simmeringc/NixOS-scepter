# The whole backup layer: restic snapshots to Backblaze B2, client-side encrypted, plus a
# monthly deep verify that re-downloads a sample so the backup proves it restores.
# Credentials come from security/sops.nix. Design and phasing:
# subsystems/storage/2026-08-08_backup-encryption-plan.md.
#
# ONE REPOSITORY PER PHYSICAL DISK, and the bucket is named after the disk:
#
#   ssd1:  s3:<endpoint>/<user>-ssd1, holding everything on the NVMe (/home plus /srv)
#   hdd1:  s3:<endpoint>/<user>-hdd1, holding the media vault, once it exists
#
# REACHED OVER B2'S S3-COMPATIBLE API, NOT restic's native `b2:` BACKEND. That is a
# forced move, not a preference, and it is worth knowing why before anyone "simplifies"
# the URLs back:
#
# Backblaze's Multi-Bucket Application Keys can only authorize against v4 of the native
# API. `b2 key create --bucket X` mints one of those now, restic's b2 backend still calls
# b2_authorize_account at v3, and the pairing fails outright with
# "400: This request is not currently supported on API version number 3". Seen here on
# the very first scheduled run; restic/restic#5741.
#
# The S3 path never calls b2_authorize_account, so the whole version question disappears.
# It is also restic's most exercised backend, and it makes the plan's claim that B2 is
# interchangeable rather than a lock-in literally true: point the endpoint elsewhere and
# the repo moves. The alternative fix, re-minting v3-shaped single-bucket keys, would have
# kept us on a backend with a five-month-old open auth bug.
#
# The naming is the point. "Which bucket holds my stuff?" should be answerable by asking
# which drive it was on, without consulting this file. Numbered from 1 so a second disk of
# either kind is ssd2/hdd2 and nothing has to be renamed to make room for it.
#
# Resist splitting one disk across repos again: the previous shape had a separate hourly
# Documents repo, which meant two answers to that question and stored the same files twice.
#
# This is the ONLY backup tool, deliberately. Both single-tool alternatives and the
# two-tool split were weighed on measurements from this machine; do not add a second tool
# without reading the plan's alternatives section first.
#
# Two policies here that look like mistakes and are not, documented again at each site:
#   1. The ssd1 job takes EVERYTHING under /home, with no --exclude-caches and an exclude
#      list that exists ONLY to keep secrets off the wire, never to save space. What keeps
#      that from swallowing the 4 TB vault is that ~/media is a symlink, not a mount,
#      because restic stores symlinks rather than following them.
#   2. Both repos keep 30 days of history (the ssd1 one hour by hour for the last week),
#      the same number as the buckets' lifecycle rule, so a deletion is final after 30
#      days on restic's side and on Backblaze's alike. Decided 2026-09-05; until then the
#      hdd1 repo was never pruned (an archive), which the storage plan records.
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

      # TWO BUCKETS, one per disk, and they also happen to divide by retention, which is
      # what makes the split safe rather than merely tidy. The ssd1 bucket must permit
      # deletion, because prune hides objects and a lifecycle rule has to reap them. The
      # hdd1 bucket must not, ever. Keeping them apart means "nothing is deleted from the
      # archive" is enforced by that bucket having no lifecycle rule and its key having no
      # delete capability, rather than by a prefix-scoped rule whose typo would eat the
      # archive silently. Each bucket has its own scoped key, hence its own sops env file.
      jobs = {
        # The NVMe: all of it, hourly.
        #
        # Hourly rather than nightly because restic skips unchanged files from its local
        # cache, so a run with nothing new is a stat pass rather than a re-read of 88 GB.
        # It costs almost nothing and it is what preserves same-day recovery for work in
        # progress, which is the reason the old Documents-only job ran hourly.
        ssd1 = {
          bucket = cfg.ssd1Bucket;
          envSecret = "restic/b2-env-ssd1";
          paths = [
            config.my.user.home
            "/srv/immich" # empty today; covered from day one so photos are backed up the moment Immich is populated

            # NOTHING FROM /var/lib, and the directory was walked in full (2026-08-31)
            # rather than sampled, because "that service keeps state there" is a standing
            # invitation to bolt on one path at a time. Each candidate failed differently,
            # so the reasons are worth more than the conclusion:
            #
            #   opensnitch     its rules are all symlinks into the store, written by
            #                  security/opensnitch.nix. A rebuild reproduces them exactly.
            #   sbctl          an empty files.json and no keys. Revisit when lanzaboote
            #                  lands (backlog/2026-08-19_staged-rollout.md).
            #   tailscale      deliberately not restored: a replacement machine mints a
            #                  fresh node key and an existing signing node re-signs it
            #                  (subsystems/portability/2026-08-19_machine-rebuild.md, R6).
            #                  Restoring the old key resurrects the very node that
            #                  document's theft procedure exists to revoke.
            #   postgresql     restic walking a live database stores a torn copy that
            #                  restores into corruption. Immich writes a consistent dump
            #                  to <mediaLocation>/backups at 02:00 (services/immich.nix),
            #                  which the /srv/immich line above already carries.
            #   nixos-manager  the case worth stating, because subjects.tsv IS
            #                  irreplaceable and still does not belong here. It labels
            #                  generations by the rev baked into each one, and the
            #                  generations themselves live in /nix/var/nix/profiles, which
            #                  no repo here covers and no restore recreates. A rebuilt
            #                  machine starts at generation 1 with nothing for those rows
            #                  to describe, and the activation script repopulates the file
            #                  from git as new generations land.
            #
            # The test that sorted these is not "could this be recreated" but "does
            # restoring it do anything on the machine that receives it". Irreplaceable and
            # worth backing up are different properties, and nixos-manager is the one that
            # has the first without the second.
          ];

          # Near-empty on purpose: the whole disk is backed up, with nothing skipped for
          # SIZE. `/home` holds this one account, so the path above already means
          # everything under it. Steam's 36 GB of game installs and the 4.7 GB of speech
          # models are included knowing they are free to re-download; the operator chose
          # completeness over a smaller repo, and the difference is roughly $0.25/month.
          #
          # THE ONLY ADMISSIBLE REASON TO ADD A LINE HERE IS THAT THE DATA MUST NOT LEAVE
          # THIS MACHINE. Not size, not churn, not tidiness. A path excluded for secrecy
          # is a deliberate hole in the restore, so each one states what it is and why.
          #
          # The one thing that keeps this from meaning "and the 4 TB media vault too" is
          # that `~/media` is a SYMLINK into the vault, and restic stores a symlink rather
          # than following it. That is the only guard, so converting it to a bind mount
          # would silently push the entire library into this repo and bill it twice. See
          # subsystems/storage/2026-08-16_media-vault-plan.md.
          exclude = [
            # Clipboard history (desktop/niri/niri-clipboard.nix). cliphist stores the
            # plaintext of everything ever copied, which on any real desktop means
            # passwords out of Bitwarden, API tokens, recovery codes and 2FA seeds. It is
            # an accidental credential store, so it is the one category of file that must
            # not be uploaded even encrypted: a restic snapshot is kept for 30 days and a
            # secret pasted once would outlive its own rotation.
            #
            # Excluded as a DIRECTORY, not as `db`, so a future cliphist that splits out
            # an image or index store is covered without anyone noticing it needed to be.
            #
            # Losing it in a restore costs nothing. It is regenerable state by design, and
            # niri-clipboard.nix already treats it as app-managed rather than config.
            "${config.my.user.home}/.cache/cliphist"
            # The T7's Cryptomator vault mounts under home while it is unlocked
            # (storage/cryptomator.nix): 1.6 TB that is the vault's own copy, already in
            # the hdd1 repository from its source. Root cannot even enter the FUSE mount
            # (no allow_other), which turned the 2026-09-05 final run into a warning
            # exit; excluded so the job neither errors on it nor ever ingests it.
            "${config.my.user.home}/.local/share/Cryptomator/mnt"
          ];

          # :00 every hour. 02:xx still lands after Immich's 02:00 database dump
          # (services/immich.nix), so a snapshot carries a fresh dump beside the photos.
          timer = "hourly";

          # 30 days of history, with the last week kept hour by hour (90 until
          # 2026-09-05; 30 matches the buckets' lifecycle rule).
          #
          # TIME-BASED, not count-based, and that is a security property rather than a
          # preference: a compromised client can spam snapshots to rotate real history out
          # of a `--keep-last N` policy, and cannot do that to a window measured in days.
          # Required by subsystems/security/plans/2026-08-08_endpoint-security-plan.md.
          prune = [
            "--keep-within-hourly 7d"
            "--keep-within-daily 30d"
          ];

          verifyOnCalendar = "*-*-01 04:00:00";
          verifySubset = "10%";
        };
      }
      # The HDD, once the vault exists (M2 of the vault plan sets hdd1Path). Inert until
      # then, because restic errors on a path that is not there.
      // lib.optionalAttrs (cfg.hdd1Path != null) {
        hdd1 = {
          # Its own bucket and its own key: see the two-buckets note above.
          bucket = cfg.hdd1Bucket;
          envSecret = "restic/b2-env-hdd1";
          paths = [ cfg.hdd1Path ];
          exclude = [ ];

          # Daily. The library is write-once, so a run with nothing new is a cheap stat
          # pass; the cost of weekly would be a seven-day window in which a newly added
          # file exists in exactly one place.
          timer = "03:30";

          # 30 days of daily history, since 2026-09-05. Until then this list was empty by
          # design (no `forget` at all: an append-only archive, so a file deleted from the
          # vault stayed recoverable for years), and the storage plan argues that side at
          # length. The decision that replaced it: one number everywhere. A deletion is
          # final after 30 days here, in the ssd1 repo, and in Backblaze's recycle bin,
          # and the operator holds that clock on both layers. Know what it costs: a file
          # removed from the vault and not missed within 30 days is gone. Time-based, like
          # ssd1's, for the same spam-resistance reason.
          prune = [ "--keep-within-daily 30d" ];

          # A SIZE, not a fraction, and the difference is the whole point. This said "1/12"
          # with a comment claiming it was "a rotating twelfth each month". restic's own
          # help is explicit that it is not: `n/t` selects "specific part" n and `x%` or a
          # size selects "a random subset". So 1/12 re-read THE SAME twelfth every month
          # forever - 8.3% of the archive verified, the other 91.7% never touched, for as
          # many years as the timer ran.
          #
          # It was also unaffordable. That comment was written against an empty repo; a
          # twelfth of the 1.3 TiB now in here is ~108 GiB in one night, against a B2
          # download cap of about 101 GB/day. The first real run would have hit the cap.
          #
          # A byte budget fixes both at once: random packs each month, so coverage
          # accumulates instead of standing still, and a cost that is known in advance
          # rather than proportional to an archive that only grows. 50 GiB is about $0.27
          # of egress and roughly half the daily cap. Raise it if the cap goes up; it is a
          # money knob, not a correctness one.
          verifyOnCalendar = "*-*-22 04:00:00";
          verifySubset = "50G";
        };
      };

      # The repository URL for a bucket. Centralized so the endpoint appears once: the
      # backup units and the verify units must agree, and a mismatch would send a verify
      # at a repository that does not exist while reporting nothing wrong.
      repoUrl = bucket: "s3:${cfg.s3Endpoint}/${bucket}";
    in
    {
      options.my.services.restic = {
        enable = lib.mkEnableOption "restic backups to Backblaze B2 over its S3-compatible API (one repository per disk, hourly SSD, daily HDD, monthly verify)";

        s3Endpoint = lib.mkOption {
          type = lib.types.str;
          default = "s3.us-west-001.backblazeb2.com";
          description = ''
            Host of the S3-compatible endpoint the repositories live behind. Shown on each
            bucket's page in the B2 console, and REGION-SPECIFIC: the number in
            `us-west-001` is part of the address, not decoration, so a bucket created in
            another region needs its own value here.

            B2's S3 API rather than restic's native `b2:` backend, because a Multi-Bucket
            Application Key (what `b2 key create --bucket` now produces) can only authorize
            against native API v4, and restic's b2 backend still calls v3. See the header.
          '';
        };

        ssd1Bucket = lib.mkOption {
          type = lib.types.str;
          default = "${config.my.user.name}-ssd1";
          defaultText = lib.literalExpression ''"''${config.my.user.name}-ssd1"'';
          description = ''
            B2 bucket holding the NVMe's repository, scoped to the sops
            `restic/b2-env-ssd1` key.

            Carries a 30-day `daysFromHidingToDeleting` lifecycle rule, because prune
            hides objects and something has to reap them.

            That 30 days is also the ransomware reaction window, and it is the number to
            check if this design is ever audited: a compromised client can drive restic to
            forget real history, the delete-less key turns those deletions into hides, and
            this rule is what eventually makes them permanent. Shortening it shortens the
            time available to notice.
          '';
        };

        hdd1Bucket = lib.mkOption {
          type = lib.types.str;
          default = "${config.my.user.name}-hdd1";
          defaultText = lib.literalExpression ''"''${config.my.user.name}-hdd1"'';
          description = ''
            B2 bucket holding the media vault's repository, scoped to the sops
            `restic/b2-env-hdd1` key. Separate from `ssd1Bucket` so a leaked credential
            reaches one repository rather than both.

            Both buckets carry the same 30-day `daysFromHidingToDeleting` rule (read from
            the API 2026-09-05), and since that day this repository is pruned to 30 days
            of daily history like the ssd1 one, so the rule is what reaps what prune
            hides here too. The key stays delete-less: prune turns deletions into hides,
            and the 30 days are the window to notice a wrong one.
          '';
        };

        hdd1Path = lib.mkOption {
          type = lib.types.nullOr lib.types.path;
          default = null;
          example = "/vault";
          description = ''
            Mount point of the media vault, which adds the second repository. Null until
            the vault exists (M2 of subsystems/storage/2026-08-16_media-vault-plan.md);
            restic fails a job whose path is absent, so this stays unset rather than
            pointing at nothing. Setting it also starts requiring the
            `restic/b2-env-hdd1` secret.

            That repository keeps 30 days of daily history (since 2026-09-05; never
            pruned before that), so a file deleted from the vault is recoverable for 30
            days and then gone, the same window Backblaze gives a deleted object.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        # Decrypted by security/sops.nix at activation, and ROOT-OWNED, which is the
        # default and must stay the default. These three files are the repo password and
        # the two B2 keys: between them they decrypt every backup this machine has.
        # Backrest once chowned two of them to the user so its dashboard could
        # read them, which put them in reach of anything running as the user. Backrest is
        # gone and so is the exception. Nothing should reintroduce an `owner` here without
        # arguing why a non-root process needs to read the backups' keys.
        #
        # One repo password across both repos; separate B2 credentials per bucket, because
        # each bucket has its own scoped key. Declared from the job set so the hdd1 env
        # file is only required once the hdd1 job actually exists.
        #
        # Each env file holds AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY, not
        # B2_ACCOUNT_ID/B2_ACCOUNT_KEY, because these repositories are reached over B2's
        # S3-compatible API (see the header). The values are still a B2 application key ID
        # and key; only the variable names change, since restic reads S3 credentials under
        # the AWS names whatever the provider is.
        sops.secrets = {
          "restic/password" = { };
        }
        // lib.genAttrs (lib.unique (lib.mapAttrsToList (_: job: job.envSecret) jobs)) (_: { });

        services.restic.backups = lib.mapAttrs (name: job: {
          # One repo per bucket, so it sits at the bucket root and the URL stays readable.
          repository = repoUrl job.bucket;
          passwordFile = config.sops.secrets."restic/password".path;
          environmentFile = config.sops.secrets.${job.envSecret}.path;
          # Creates the repo on first run, so first enable needs no manual `restic init`.
          initialize = true;

          inherit (job) paths exclude;
          # No extraBackupArgs, and specifically no `--exclude-caches`: it silently drops
          # any directory a tool has marked with CACHEDIR.TAG, which is an exclusion
          # mechanism by another name and contradicts the empty exclude lists above.
          # Completeness is the policy here; leave this off.

          timerConfig = {
            OnCalendar = job.timer;
            # Persistent catches up a run missed while powered off; the delay keeps the
            # two jobs from starting the same second at boot.
            Persistent = true;
            RandomizedDelaySec = "10m";
          };

          # Retention enforced after each run; prune actually deletes unreferenced data.
          # This is the policy that ages snapshots out, so changing it changes what is
          # recoverable.
          pruneOpts = job.prune;
        }) jobs;

        # Monthly deep verify per repo: restic check re-downloads a slice and
        # cryptographically verifies it. This is what turns "we have backups" into "we
        # have restores". Separate from the nixpkgs module's runCheck, which would run
        # after every backup (too much egress for an hourly).
        #
        # Bucket and credentials come from the job, not from cfg: the two repos live in
        # different buckets behind different keys, and a hardcoded one here would point a
        # verify at a repo that does not exist.
        systemd.services = lib.mapAttrs' (
          name: job:
          lib.nameValuePair "restic-verify-${name}" {
            description = "restic deep verify (read-data subset) of the ${name} repo";
            serviceConfig = {
              Type = "oneshot";
              EnvironmentFile = config.sops.secrets.${job.envSecret}.path;
              # restic keeps a local metadata cache; give the unit a managed one so verify
              # runs do not re-download indexes every month.
              CacheDirectory = "restic-verify-${name}";
            };
            environment = {
              RESTIC_REPOSITORY = repoUrl job.bucket;
              RESTIC_PASSWORD_FILE = config.sops.secrets."restic/password".path;
              RESTIC_CACHE_DIR = "/var/cache/restic-verify-${name}";
            };
            # --retry-lock, because without it a verify that lands on a running backup does
            # not wait, it DIES. restic's default is no retries at all: the hdd1 verify
            # fired at 04:00 on 2026-08-22 into the initial upload's exclusive lock, waited
            # "up to 0s", exited 11, and - there being no retry and no second timer that
            # month - simply did not happen until the following month. An hour of patience
            # costs nothing on a job that runs monthly and would have turned that miss into
            # a wait.
            script = "${pkgs.restic}/bin/restic check --retry-lock=60m --read-data-subset=${job.verifySubset}";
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
