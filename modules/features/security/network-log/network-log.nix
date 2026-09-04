# network-log: the third stream. auditd records what RAN and journald records what
# services SAID; neither records what this machine CONNECTED TO. OpenSnitch watches every
# connection but keeps its history in the GUI, which log-only mode never starts, so those
# events are discarded as they happen. That leaves network activity the one part of the
# posture with no durable record at all.
#
# What this owns: three collectors for the WHOLE host (every process, boxed or not),
# each writing its own file, which log-archive files under network/ in the archive
# (flows, attribution, connect) beside audit and journal:
#   network.log     - every connection, from conntrack. The flow record.
#   attribution.log - which process owns each socket, sampled every 2s.
#   connect.log     - every connection at the instant the kernel makes it (eBPF), with
#                     program, destination, and the confined app that owns it. Catches
#                     what sampling cannot: a connection that opens and closes between
#                     two samples, which is the shape a beacon uses.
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
# conntrack reports addresses and ports but never PIDs, which is why attribution is a
# separate collector rather than a field on the flow record. Two of them, for now: the
# sampler reads the socket table (complete per-socket detail, but blind to anything
# shorter than its interval), and the eBPF probe fires at connect time (nothing missed,
# and it carries the destination and the box tag too). The probe is the intended
# long-term answer; the sampler stays until the two have been compared on real traffic.
#
# Volume was the open question and `network-log-measure` answered it: 840 connections
# per hour, 3.9 MB/day compressed, 1.38 GB/year, against the audit stream's 26 GB/year on
# a vault sized for decades. Re-measure when the workload changes; the measurement is the
# gate that keeps this from repeating the raw auditd log's 98.7 GB.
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
          # every state change (the same flow would otherwise appear 3-4 times). That is
          # the only reduction here, and it is deduplication rather than filtering.
          #
          # NOTHING ELSE IS FILTERED, deliberately. Earlier revisions dropped DNS, then
          # loopback and LAN/multicast, on a "value not volume" argument. That argument
          # was wrong in a way worth recording so it is not re-made: if the objection is
          # value, the fix is filtering at READ time, which is reversible, not at RECORD
          # time, which is permanent. A filter here is a question permanently made
          # unanswerable, and post-incident is exactly when the discarded records are
          # wanted.
          #
          # What the discarded categories would actually have cost:
          #   - LAN traffic is how a pivot to another device on the network looks (the
          #     router, a printer, a TV). Dropping it leaves that attack path traceless.
          #   - Loopback is how one compromised local service talking to another looks.
          #     "It cannot leave the machine" is true in isolation and misleading in a
          #     chain.
          #   - DNS records cannot show WHAT was resolved, so they are near-useless, but
          #     near-useless is not harmful, and at this rate there is no reason to spend
          #     a permanent blind spot on tidiness.
          #
          # The economics settle it: measured 2026-08-29 at 1.38 GB/year unfiltered,
          # against the audit stream's 26 GB/year on a vault already sized for decades of
          # that. Full capture costs about 5% of a stream this machine already keeps.
          # Capture canonically, filter at read time -- the same treatment audit and
          # journal already get.
          exec conntrack -E -e NEW -o timestamp
        '';
      };

      # Attribution: conntrack knows the flow, this knows who opened it. Separate
      # collector rather than one merged stream because the two have different failure
      # modes and different privilege needs, and a reader correlates them by port and
      # time. writePython3Bin runs flake8 at build time, so a typo fails the rebuild
      # rather than a timer at 03:00 nobody is watching. E501 because flake8 wants 79
      # columns and this repo formats to 100.
      attributor = pkgs.writers.writePython3Bin "network-log-attribute" {
        flakeIgnore = [ "E501" ];
      } (builtins.readFile ./attribute.py);

      # Resolves the pid on each event to the confined app that owns it, which is the
      # last thing the sampler did that the probe could not. A kernel program cannot read
      # another process's environment, so this rides the live stream and reads it while
      # the process is still alive -- post-processing the file would miss exactly the
      # short-lived processes the probe exists to catch.
      boxResolver = pkgs.writers.writePython3Bin "network-log-resolve-boxes" {
        flakeIgnore = [ "E501" ];
      } (builtins.readFile ./resolve-boxes.py);

      # Connect-time attribution: the kernel reports each connection as it is made, with
      # the program and the destination, so nothing can open and close between samples
      # unseen. Runs ALONGSIDE the sampler for now, deliberately: two independent records
      # let the new one be shown to catch strictly more before the old one is retired.
      # The .bt script beside this file carries the probe definitions.
      connectTracer = pkgs.writeShellApplication {
        name = "network-log-connect-trace";
        runtimeInputs = [
          pkgs.bpftrace
          boxResolver
        ];
        text = ''
          # -q suppresses bpftrace's own banner; the script prints its own ready line,
          # which is the health signal that the probes actually attached. Piped through
          # the resolver so every event carries its app tag before it is written.
          exec bpftrace -q ${./connect-trace.bt} | network-log-resolve-boxes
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

        connectTrace = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Connect-time attribution via eBPF: the kernel reports every connection as it
            is made, closing the sampler's blind spot on connections that open and close
            between two samples (the shape a beacon uses). Verified on this kernel
            (6.18, BTF present) against deliberately sub-second connections.

            Runs alongside the sampler rather than replacing it, so the two records can
            be compared before either is trusted alone.
          '';
        };

        attributionInterval = lib.mkOption {
          type = lib.types.int;
          default = 60;
          description = ''
            Seconds between socket-table samples. 60 rather than the original 2 because
            the eBPF probe now owns the short-connection case: it fires at connect time,
            so nothing slips between samples. What is left for the sampler is the one
            thing the probe structurally cannot do -- see connections that were ALREADY
            OPEN when it started, which is what a service restart (a rebuild, a crash)
            otherwise loses forever.

            Measured cost of that change: the 2s sampler burned 118 CPU-seconds/hour
            (3.3% of one core) walking every process's file table whether anything had
            happened or not; at 60s that is ~4, on par with the probe itself. It also
            serves as an independent cross-check that the probe is still recording.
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
              Restart = "always"; # a collector's value is continuity: a clean exit is still an outage
              RestartSec = 5;
              ExecStart = "${lib.getExe pkgs.bash} -c '${lib.getExe recorder} >> ${cfg.directory}/network.log'";
            };
          };

          systemd.services.network-log-attribute = {
            description = "Connection attribution (socket table -> ${cfg.directory})";
            wantedBy = [ "multi-user.target" ];
            after = [ "network.target" ];
            serviceConfig = {
              Type = "simple";
              # Reading other processes' socket ownership, and entering a confined app's
              # network namespace, are what this needs and all it needs.
              #
              # AmbientCapabilities as well as the bounding set, and the distinction is
              # what made the first version useless: a bounding set PERMITS capabilities,
              # it does not GRANT them, so the process held none and `ss` could not read
              # /proc/<pid>/fd for any process outside its own user. Measured effect:
              # 43 of 51 records came back with process=null, which reads exactly like
              # "these sockets have no owner" rather than "this cannot see the owner".
              # CAP_DAC_READ_SEARCH is the one that made attribution work, and its
              # absence is why four earlier theories all missed. `ss` maps a socket to
              # its process by reading /proc/<pid>/fd, a 0500 directory owned by that
              # process's user. Root normally walks past that by DAC override, but a
              # restricted CapabilityBoundingSet drops the capability that grants it, so
              # this unit could read only root's own processes. The symptom named exactly
              # the root-owned daemons (passt, tailscaled, NetworkManager) and nothing of
              # the user's, while `ss` run from a root shell named every socket -- which
              # is what made it look like an environment problem rather than a missing
              # capability. Measured: 8 of 42 before, and the bounding set was the
              # difference.
              AmbientCapabilities = [
                "CAP_DAC_READ_SEARCH"
                "CAP_SYS_PTRACE"
                "CAP_SYS_ADMIN"
                "CAP_NET_ADMIN"
              ];
              CapabilityBoundingSet = [
                "CAP_DAC_READ_SEARCH" # read other users' /proc/<pid>/fd
                "CAP_SYS_PTRACE" # read /proc/<pid> socket ownership across users
                "CAP_SYS_ADMIN" # nsenter into a box's network namespace
                "CAP_NET_ADMIN"
              ];
              NoNewPrivileges = true;
              ProtectSystem = "strict";
              ProtectHome = "read-only"; # the runtime dir holds the box socket names
              # PrivateTmp is deliberately OFF here, unlike every other service in this
              # repo. It puts the unit in its own mount namespace, and `ss` maps a socket
              # to its owning process through /proc/<pid>/fd inode links that do not
              # resolve across that boundary: the unit still runs as uid 0 with
              # CAP_SYS_PTRACE and still sees every socket, but silently reports most of
              # them as ownerless. Measured: root's own `ss` named 43 of 43 while the
              # unit named 8 of 48, and the difference was this line. The failure shape is
              # the dangerous one -- "process": null reads like "this socket has no owner"
              # rather than "this could not look".
              PrivateTmp = false;
              ProtectKernelTunables = true;
              ProtectKernelModules = true;
              ProtectControlGroups = true;
              RestrictRealtime = true;
              LockPersonality = true;
              ReadWritePaths = [ cfg.directory ];
              Restart = "always"; # a collector's value is continuity: a clean exit is still an outage
              RestartSec = 5;
              Environment = [
                "NETWORK_ATTRIB_LOG=${cfg.directory}/attribution.log"
                "NETWORK_ATTRIB_SS=${pkgs.iproute2}/bin/ss"
                "NETWORK_ATTRIB_INTERVAL=${toString cfg.attributionInterval}"
                "PATH=${
                  lib.makeBinPath [
                    pkgs.iproute2
                    pkgs.util-linux
                    pkgs.procps
                  ]
                }"
              ];
              ExecStart = lib.getExe attributor;
            };
          };

          systemd.services.network-log-connect = lib.mkIf cfg.connectTrace {
            description = "Connect-time attribution (eBPF -> ${cfg.directory})";
            wantedBy = [ "multi-user.target" ];
            after = [ "network.target" ];
            serviceConfig = {
              Type = "simple";
              # eBPF attachment is a privileged operation and these are the capabilities
              # it needs: BPF to load the programs, PERFMON to attach the probes, and
              # SYS_RESOURCE for the memory lock a loaded program holds. Everything else
              # is taken away, and the unit reads nothing from disk but its own script.
              # DAC_READ_SEARCH for the same reason the sampler needs it: the resolver
              # reads /proc/<pid>/environ to name the confined app, and that file is
              # readable only by the process's own user unless DAC is overridden. Without
              # it every event from another user's process is tagged app=? -- which is
              # honest, but useless. This is the second unit to hit that exact gap; the
              # lesson is that any collector reading another user's /proc needs it
              # explicitly, because a restricted bounding set drops what root would
              # otherwise have.
              # DAC_READ_SEARCH and SYS_PTRACE both: /proc/<pid>/environ is gated by a
              # ptrace-mode check as well as by file permissions, and a root process with
              # a restricted bounding set satisfies neither for another user's process.
              # The sampler unit carries both for the same reason; this one shipped with
              # only the first, which is the narrower half.
              AmbientCapabilities = [
                "CAP_BPF"
                "CAP_PERFMON"
                "CAP_SYS_RESOURCE"
                "CAP_DAC_READ_SEARCH"
                "CAP_SYS_PTRACE"
              ];
              CapabilityBoundingSet = [
                "CAP_BPF"
                "CAP_PERFMON"
                "CAP_SYS_RESOURCE"
                "CAP_DAC_READ_SEARCH"
                "CAP_SYS_PTRACE"
              ];
              NoNewPrivileges = true;
              ProtectHome = true;
              ProtectSystem = "strict";
              # bpftrace compiles its programs through a temporary file, so it needs
              # somewhere writable: under ProtectSystem=strict it fails at startup with
              # "unable to create /tmp/bpftrace.XXXXXX (Read-only file system)". PrivateTmp
              # gives it its own, which is also the tighter answer than relaxing the rest.
              # Unlike the sampler unit, nothing here reads other processes' /proc, so the
              # private mount namespace costs this collector nothing.
              PrivateTmp = true;
              ReadWritePaths = [ cfg.directory ];
              Restart = "always"; # bpftrace exits 0 on SIGTERM, which on-failure would not restart
              RestartSec = 10;
              ExecStart = "${lib.getExe pkgs.bash} -c '${lib.getExe connectTracer} >> ${cfg.directory}/connect.log'";
            };
          };

          # Rotation by size, mirroring LAUREL's shape so log-archive can treat this as a
          # third source without a special case. copytruncate because the recorder holds
          # the file open and must not be restarted to rotate: a restart is a gap in the
          # record, which is the same reason auditd carries RefuseManualStop.
          services.logrotate.settings.network-log = {
            files = [
              "${cfg.directory}/network.log"
              "${cfg.directory}/attribution.log"
              "${cfg.directory}/connect.log"
            ];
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
