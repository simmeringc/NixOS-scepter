# network-log: the third stream. auditd records what RAN and journald records what
# services SAID; neither records what this machine CONNECTED TO. OpenSnitch watches every
# connection but keeps its history in the GUI, which log-only mode never starts, so those
# events are discarded as they happen. That leaves network activity the one part of the
# posture with no durable record at all.
#
# What this owns: a connection recorder for the WHOLE host (every process, boxed or not),
# writing one line per new outbound connection to its own file, which log-archive then
# carries to the vault beside the audit and journal streams.
#
# Why conntrack rather than the alternatives:
#   - It is the kernel's own connection table, so it sees every process without a per-app
#     agent, and it does not care that a confined app's traffic is proxied by pasta.
#   - iptables/nftables LOG targets emit per-PACKET, which is orders of magnitude more
#     volume for the same information.
#   - OpenSnitch has the best attribution (it knows the program) but no headless store;
#     it stays the live GATE, and this is the RECORD. Wiring its decisions in here is a
#     later step, not this module's job.
#
# What it deliberately does NOT do yet: attribute a connection to a process. conntrack
# reports addresses and ports, not PIDs. Per-app attribution for confined apps comes from
# each box's own pasta instance (a separate step); host-wide attribution needs either
# OpenSnitch's stream or an eBPF probe, and both are follow-ups. Recording the flows
# first is still strictly better than the nothing that exists today.
#
# Volume is the open question and the reason for `measure` mode: audit taught this repo
# that an unbounded recorder fills a disk (98.7 GB of raw auditd, 8.5 GB/day, found only
# when it was two months from filling root). Run the measurement, read the rate, then
# decide the retention. Nothing here is left running unattended until that number exists.
{
  flake.modules.nixos.networkLog =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.security.networkLog;

      # One line per new connection, timestamped, in a shape the archiver can compress and
      # a human can grep. conntrack's own -o timestamp gives the clock; the rest is its
      # native event format, which is already one line per event.
      recorder = pkgs.writeShellApplication {
        name = "network-log-record";
        runtimeInputs = [
          pkgs.conntrack-tools
          pkgs.coreutils
        ];
        text = ''
          # -E event mode, -e NEW so this records connection ESTABLISHMENT rather than
          # every state change (the same flow would otherwise appear 3-4 times).
          #
          # DNS is dropped downstream rather than at the source: conntrack's event mode
          # takes no port filter (only -p/-f, verified 2026-08-29), so grep is the filter.
          # The reason is value, not volume. conntrack reports the flow, not the payload,
          # so a port-53 record says only "this machine asked its resolver something" --
          # the queried NAME, the one genuinely useful signal (a beacon resolving its
          # command domain), is exactly what conntrack cannot see. Measured 2026-08-29:
          # DNS dominated the sample, so keeping it would spend most of the stream on
          # records that cannot answer the question they appear to answer. Name-level
          # visibility, if wanted later, comes from the resolver's own query log.
          #
          # --line-buffered so a crash cannot lose a buffer's worth of history, and
          # `|| true` on the pipeline's grep so an empty match never kills the recorder.
          exec conntrack -E -e NEW -o timestamp \
            | grep --line-buffered -v 'dport=53 ' \
            || true
        '';
      };

      # The measurement: run the recorder for a bounded window, then report the rate and
      # the projected daily volume, compressed and uncompressed. This is the number that
      # decides retention, and it is deliberately a separate verb from the always-on
      # service so it can be run by hand before anything is left recording.
      measurer = pkgs.writeShellApplication {
        name = "network-log-measure";
        runtimeInputs = [
          pkgs.conntrack-tools
          pkgs.coreutils
          pkgs.zstd
          pkgs.gawk
        ];
        text = ''
          WINDOW="''${1:-300}"
          TMP="$(mktemp -d)"
          # shellcheck disable=SC2064
          trap "rm -rf '$TMP'" EXIT

          echo "measuring new connections for ''${WINDOW}s ..."
          # conntrack runs until killed; timeout ends the window. rc 124 is the expected
          # timeout exit and is not a failure here.
          timeout "$WINDOW" conntrack -E -e NEW -o timestamp > "$TMP/sample.txt" 2>/dev/null || true

          LINES=$(wc -l < "$TMP/sample.txt")
          BYTES=$(stat -c %s "$TMP/sample.txt")
          zstd -12 -q -o "$TMP/sample.zst" "$TMP/sample.txt" 2>/dev/null || true
          ZBYTES=$(stat -c %s "$TMP/sample.zst" 2>/dev/null || echo 0)

          awk -v l="$LINES" -v b="$BYTES" -v z="$ZBYTES" -v w="$WINDOW" 'BEGIN {
            if (w <= 0) { print "bad window"; exit 1 }
            perhr = l * 3600 / w
            rawday = b * 86400 / w
            zday  = z * 86400 / w
            ratio = (z > 0) ? b / z : 0
            printf "connections/hour   %.0f\n", perhr
            printf "raw per day        %.1f MB\n", rawday / 1048576
            printf "compressed per day %.1f MB  (zstd -12, %.1fx)\n", zday / 1048576, ratio
            printf "compressed per year %.2f GB\n", zday * 365 / 1073741824
          }'

          echo
          echo "sample (first 3 events):"
          head -3 "$TMP/sample.txt" || true
        '';
      };
    in
    {
      options.my.security.networkLog = {
        enable = lib.mkEnableOption ''
          host-wide connection recording (conntrack -> its own stream on disk).

          Leave this off until `network-log-measure` has reported the rate on this
          machine: an unbounded recorder is how the raw auditd log reached 98.7 GB.
        '';

        directory = lib.mkOption {
          type = lib.types.path;
          default = "/var/log/network";
          description = ''
            Where the connection record is written. Its own directory rather than the
            journal, because this stream is high-rate and repetitive: journald's days-long
            rotation would discard it long before the archiver could carry it to the
            vault, which is the same reason the audit stream lives outside the journal.
          '';
        };

        maxSizeMB = lib.mkOption {
          type = lib.types.int;
          default = 256;
          description = ''
            Size of one log file before rotation, in MB. Matches LAUREL's file size so the
            archiver sees the same shape from both streams. A hard bound on disk use until
            the measured rate justifies a different one.
          '';
        };

        keepFiles = lib.mkOption {
          type = lib.types.int;
          default = 8;
          description = ''
            How many rotated files stay on the SSD. The live window only has to outlast
            the nightly archiver, exactly as with LAUREL: the vault holds the long record,
            this holds the working set.
          '';
        };
      };

      config = lib.mkMerge [
        # The measurement tool is always available, even with recording off: reading the
        # rate is the prerequisite for turning recording on, so it must not require it.
        { environment.systemPackages = [ measurer ]; }

        (lib.mkIf cfg.enable {
          environment.systemPackages = [ recorder ];

          systemd.tmpfiles.rules = [
            # 0750 root:root. Connection records are as sensitive as the audit stream:
            # they carry every address this machine talks to.
            "d ${cfg.directory} 0750 root root -"
          ];

          systemd.services.network-log = {
            description = "Connection recorder (conntrack -> ${cfg.directory})";
            wantedBy = [ "multi-user.target" ];
            after = [ "network.target" ];
            serviceConfig = {
              Type = "simple";
              # NET_ADMIN is what reading the kernel connection table requires; nothing
              # else here needs privilege, so everything else is taken away.
              AmbientCapabilities = [ "CAP_NET_ADMIN" ];
              CapabilityBoundingSet = [ "CAP_NET_ADMIN" ];
              NoNewPrivileges = true;
              ProtectSystem = "strict";
              ProtectHome = true;
              PrivateTmp = true;
              PrivateDevices = true;
              ProtectKernelTunables = true;
              ProtectKernelModules = true;
              ProtectControlGroups = true;
              RestrictNamespaces = true;
              RestrictRealtime = true;
              LockPersonality = true;
              MemoryDenyWriteExecute = true;
              ReadWritePaths = [ cfg.directory ];
              Restart = "on-failure";
              RestartSec = 5;
              ExecStart = "${lib.getExe pkgs.bash} -c '${lib.getExe recorder} >> ${cfg.directory}/network.log'";
            };
          };

          # Rotation by size, mirroring LAUREL's shape so log-archive can treat this as a
          # third source without a special case. copytruncate because the recorder holds
          # the file open and must not be restarted to rotate: a restart is a gap in the
          # record, which is the same reason auditd carries RefuseManualStop.
          services.logrotate.settings.network-log = {
            files = "${cfg.directory}/network.log";
            size = "${toString cfg.maxSizeMB}M";
            rotate = cfg.keepFiles;
            copytruncate = true;
            missingok = true;
            notifempty = true;
            compress = false; # the archiver compresses; doing it twice wastes CPU
          };
        })
      ];
    };
}
