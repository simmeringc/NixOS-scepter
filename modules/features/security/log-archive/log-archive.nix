# log-archive: the flight recorder stops being a 7-day window and becomes a decades-long
# one. Nightly, each COMPLETED day of LAUREL audit and non-audit journal is compressed to
# one file per day under ~/nixos-logs on the root SSD, in year/month folders: audit/
# and journal/ at the top, the three network collectors under network/ (flows,
# attribution, connect).
#
# The SSD, not the vault, since 2026-09-03: the vault stopped automounting when the
# machine was parked (by decision, the handoff notes), and an archive that waits for a disk
# someone has to unlock by hand is an archive that silently stops. Home is always there.
# Off-machine copies: none while restic is off (also since the parking, by decision).
# When it is turned back on, the hourly ssd1 job covers /home and so this folder; that
# job prunes, so a day DELETED here would leave B2 ninety days later, where the vault's
# job kept everything forever. Nothing deletes archives, so in practice the record is as
# long as the SSD holds it (36 years per terabyte, below).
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
      # failed rebuild rather than a timer that fails quietly at 03:00 and is noticed
      # weeks later by the absence of files nobody was watching for. E501 is ignored
      # because flake8 wants 79 columns and this repo formats to 100.
      archiver = pkgs.writers.writePython3Bin "log-archive" {
        flakeIgnore = [ "E501" ];
      } (builtins.readFile ./log-archive.py);
    in
    {
      options.my.security.logArchive = {
        enable = lib.mkEnableOption "nightly compressed day-archive of audit and journal logs to ~/nixos-logs";

        destination = lib.mkOption {
          type = lib.types.str;
          default = "${config.my.user.home}/nixos-logs";
          defaultText = lib.literalExpression ''"''${config.my.user.home}/nixos-logs"'';
          description = ''
            Archive root. Under the home directory on the root SSD, which is always
            mounted, so the nightly run never waits on the vault (LUKS, opened by hand
            since 2026-09-03). Local only while restic is off; with it on, everything
            under /home is in the hourly ssd1 job, which prunes, so a file deleted here
            would leave B2 ninety days later. The vault path this replaced
            (/mnt/hdd-1/nixos-files/nixos-logs) sat in the never-pruned hdd1 job and
            still holds the archives written before the move.

            Named `nixos-logs` for the DISTRIBUTION and the repo, matching the
            `nixos-files/nixos-logs` folder on the backup drives: a NixOS system's
            journals, beside the NixOS configuration that produced them. Not the
            hostname - this comment said it was until 2026-09-16, when the host became
            `nixos-scepter` and the directory deliberately did not follow
            (subsystems/portability/2026-09-15_hostname-change.md, Part 4).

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
          default = "03:00";
          description = ''
            When to run. Ahead of the hdd1 restic job at 03:30 on purpose, so a day
            archived tonight also reaches B2 tonight rather than waiting until tomorrow.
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

        # The archiver runs as root, so left alone the directory and every year/month
        # folder under it would be root's. Own the root of it for the user up front, so the
        # archive reads like any other folder in home (files land 0644, folders 0755).
        systemd.tmpfiles.rules = [ "d ${cfg.destination} 0755 ${config.my.user.name} users -" ];

        systemd.services.log-archive = {
          description = "Archive completed days of audit, journal and network logs to ~/nixos-logs";

          # Root, and deliberately lightly confined. It reads LAUREL's logs and the full
          # journal, and writes through an automount that a strict ProtectSystem would
          # complicate. A confinement mistake here fails silently at 03:00 in a way nobody
          # would notice for weeks, which is a worse outcome than the narrow exposure of a
          # nightly job that only reads logs and writes compressed copies of them.
          serviceConfig = {
            Type = "oneshot";
            ExecStart = lib.getExe archiver;
            StateDirectory = "log-archive";
            StateDirectoryMode = "0700";
            Nice = 10;
            IOSchedulingClass = "idle";
            # One pass reads the whole live window (~28 GB). Idle IO keeps that off the
            # critical path of anything else awake at 03:00, restic included.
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
          description = "Nightly log archive to ~/nixos-logs";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = cfg.startAt;
            # The machine is a workstation and is often off at 03:00. Without this the run
            # is simply skipped and days age out of the live window unarchived, which is
            # the one way this design loses data.
            Persistent = true;
            RandomizedDelaySec = "2m";
          };
        };
      };
    };
}
