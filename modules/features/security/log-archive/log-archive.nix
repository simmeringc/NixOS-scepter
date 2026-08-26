# log-archive: the flight recorder stops being a 7-day window and becomes a decades-long
# one. Nightly, each COMPLETED day of LAUREL audit and non-audit journal is compressed to
# one file per day on the vault, in year/month folders, where the existing append-only
# hdd1 restic job carries it to B2.
#
# Why this exists. The 2026-08-24 breach sweep went looking for what TMOG did on
# 2026-08-22 and LAUREL had already deleted it: a 6 GB budget against a 165 MB/hour
# stream is 37 hours. The investigation survived on journald's thinner copy by luck, not
# design. Growing the live window alone would have bought days, not years; the answer to
# "walk through the system at any time" is an archive, and compression is what makes one
# affordable.
#
# The numbers that make it affordable, measured on this machine 2026-08-25 (auditd.nix
# carries the rate; re-measure both before trusting them, they drift with workload):
#
#   LAUREL JSON        55.3x at zstd -12   ->   72 MB/day   ~26 GB/year
#   journal non-audit  24.5x at zstd -12   ->    4 MB/day   ~1.4 GB/year
#                                               ---------   -----------
#                                               76 MB/day   ~27 GB/year
#
# So one terabyte is roughly 36 years. zstd -12 rather than -19 because -12 measured the
# same speed as -3 (0.06s per 62 MB) for 33% better ratio, while -19 costs 3.3s for the
# same 62 MB to gain another 8% -- minutes per day, for nothing that matters at this
# scale.
#
# The journal half is filtered to NON-AUDIT transports on purpose. journald keeps its own
# copy of the same audit stream, fragmented across ~6 entries per event and compressing
# only 5.8x; archiving it too would roughly double the bill for zero extra information.
# What remains is what LAUREL structurally cannot see -- service starts, crashes, boots.
#
# Everything about failure handling lives in log-archive.py's docstring; the short version
# is that the vault is LUKS + noauto + automount and may simply be absent, so archives
# stage on the SSD and drain when it returns, and an existing archived day is never
# overwritten by a re-derived one.
{
  flake.modules.nixos.logArchive =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.security.logArchive;

      # writePython3Bin compiles the source and runs flake8 AT BUILD TIME, so a typo is a
      # failed rebuild rather than a timer that fails quietly at 14:00 and is noticed
      # weeks later by the absence of files nobody was watching for. E501 is ignored
      # because flake8 wants 79 columns and this repo formats to 100.
      archiver = pkgs.writers.writePython3Bin "log-archive" {
        flakeIgnore = [ "E501" ];
      } (builtins.readFile ./log-archive.py);
    in
    {
      options.my.security.logArchive = {
        enable = lib.mkEnableOption "nightly compressed day-archive of audit and journal logs to the vault";

        destination = lib.mkOption {
          type = lib.types.str;
          default = "/mnt/hdd-1/nixos/logs";
          description = ''
            Archive root. Anything under the vault mount is picked up by the hdd1 restic
            job, which carries `exclude = [ ]` and `prune = [ ]`, so archives reach B2 and
            are never expired. That is deliberate for logs; point this outside the vault
            to keep them local-only.

            Scoped under a top-level directory named for the HOST, not for the kind of
            data. The vault's other top-level entries (movies, photos_videos, business)
            are content this machine merely stores; these logs are a record of the machine
            ITSELF, and if a second machine ever archives here its logs must not merge
            into these. `nixos` is the hostname, and lowercase per the repo's naming rule
            -- it names this box, not the NixOS project.

            `security-manager logs` carries the same default independently, in suite.sh.
            Change both together.
          '';
        };

        staging = lib.mkOption {
          type = lib.types.str;
          default = "/var/lib/log-archive/staging";
          description = ''
            Where finished archives wait when the vault is unreachable. At ~76 MB/day even
            a month-long outage stages about 2 GB, so this needs no separate budget.
          '';
        };

        compressionLevel = lib.mkOption {
          type = lib.types.ints.between 1 19;
          default = 12;
          description = ''
            zstd level. See the header: 12 is the measured knee on this data. Raising it
            to 19 costs roughly 50x the CPU time for 8% less size.
          '';
        };

        lookbackDays = lib.mkOption {
          type = lib.types.ints.positive;
          default = 14;
          description = ''
            How many days back to check for unarchived journal days each run. Only needs
            to exceed the journal's own live span; days beyond it are simply empty and
            cost one fast journalctl call each. The audit half needs no equivalent because
            it discovers its days from the files themselves in a single pass.
          '';
        };

        startAt = lib.mkOption {
          type = lib.types.str;
          default = "14:00";
          description = ''
            When to run. Mid-afternoon on purpose: this is a workstation, and 14:00 is the
            hour it is most reliably awake. The obvious slot is just before the hdd1 restic
            job at 03:30, which would push a day to B2 the same night — but that only helps
            on the nights the machine happens to be on, and a run that actually happens is
            worth more than one that lands early. A day archived at 14:00 waits for the
            following 03:30 restic run, so it reaches B2 about half a day later; it is on
            the vault, which is a real disk, the whole time.

            `Persistent = true` on the timer still catches a missed slot at the next boot,
            so this choice is about how often that fallback is needed, not whether the
            archive survives being asleep.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        assertions = [
          {
            assertion = config.my.security.auditd.laurel.enable or false;
            message = "my.security.logArchive.enable needs my.security.auditd.laurel.enable: the audit half of the archive reads LAUREL's output.";
          }
        ];

        systemd.services.log-archive = {
          description = "Archive completed days of audit and journal logs to the vault";

          # Root, and deliberately lightly confined. It reads LAUREL's logs and the full
          # journal, and writes through an automount that a strict ProtectSystem would
          # complicate. A confinement mistake here fails silently at 14:00 in a way nobody
          # would notice for weeks, which is a worse outcome than the narrow exposure of a
          # nightly job that only reads logs and writes compressed copies of them.
          serviceConfig = {
            Type = "oneshot";
            ExecStart = lib.getExe archiver;
            StateDirectory = "log-archive";
            StateDirectoryMode = "0700";
            Nice = 10;
            IOSchedulingClass = "idle";
            # One pass reads the whole live window (~28 GB). Since the run now lands at
            # 14:00 the machine is usually in use, so idle IO and a positive nice keep it
            # behind the user's own work. Measured at 9.8s wall clock for a full day, so
            # this is a blip rather than something to schedule around.
          };

          environment = {
            LOG_ARCHIVE_DEST = cfg.destination;
            LOG_ARCHIVE_STAGING = cfg.staging;
            LOG_ARCHIVE_LEVEL = toString cfg.compressionLevel;
            LOG_ARCHIVE_LOOKBACK_DAYS = toString cfg.lookbackDays;
            LOG_ARCHIVE_ZSTD = lib.getExe pkgs.zstd;
            LOG_ARCHIVE_JOURNALCTL = "${pkgs.systemd}/bin/journalctl";
          };
        };

        systemd.timers.log-archive = {
          description = "Daily log archive to the vault";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = cfg.startAt;
            # A workstation is not always on, even at 14:00. Without this the run is
            # simply skipped and days age out of the live window unarchived, which is the
            # one way this design loses data.
            Persistent = true;
            RandomizedDelaySec = "2m";
          };
        };
      };
    };
}
