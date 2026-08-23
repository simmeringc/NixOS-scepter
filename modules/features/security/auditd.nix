# auditd: a trimmed forensic flight recorder (endpoint security plan Part 1, Layer 4 /
# Phase 4). Not an alarm, a black box: when a supply-chain compromise is suspected, the
# surviving execve + persistence-write records are what reconstruct what ran and what it
# touched. Deliberately NOT the stock Neo23x0 ruleset, which logs read/write/socket
# broadly and taxes exactly what a compiler does; this keeps execve, module loads, and
# writes to the persistence surfaces, and nothing high-frequency.
#
# Cost note, on the record: full execve logging on a build-heavy NixOS box is the main
# overhead (a rebuild spawns many processes). Accepted as the flight-recorder price;
# measure with a before/after `make -j` and, if too heavy, narrow execve (e.g. exclude
# the nixbld build users) as the tuning lever. backlog_wait_time = 0 makes audit DROP
# events rather than stall the workload when the backlog fills.
#
# LAUREL (my.security.auditd.laurel) turns the raw audit stream into enriched single-line
# JSON at /var/log/laurel/audit.log, so the flight recorder is greppable with jq instead
# of ausearch archaeology. It rides an overlay that fixes a nixpkgs build break: laurel
# 0.7.3's bindgen chokes on src/sockaddr.h including linux/caif + linux/rose, dropped from
# the linux 7.1 UAPI headers (upstream fixed this in 0.8.0). If the plugin ever
# misconfigures at runtime, the raw auditd log is unaffected (ausearch still works).
{
  flake.modules.nixos.auditd =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.security.auditd;
      lcfg = config.my.security.auditd.laurel;
      # This user's home; the user-persistence watches are absolute paths.
      home = "/home/simmeringc";
    in
    {
      options.my.security.auditd = {
        enable = lib.mkEnableOption "trimmed auditd forensic flight recorder (execve + persistence watches)";
        laurel.enable = lib.mkEnableOption "LAUREL audisp plugin (raw audit -> enriched JSON at /var/log/laurel)";
        laurel.rotateSize = lib.mkOption {
          type = lib.types.ints.positive;
          default = 64000000;
          description = ''
            Bytes per LAUREL log generation. With generations below, this is the whole
            retention budget of the flight recorder.
          '';
        };
        laurel.generations = lib.mkOption {
          type = lib.types.ints.positive;
          default = 96;
          description = ''
            Rotated LAUREL generations to keep. 96 x 64 MB = ~6 GB, and with rotateSize
            this is the entire retention window of the flight recorder.

            Size this by MEASUREMENT, not by feel. The window is not a duration, it is a
            process budget: execve dominates the stream, so it collapses the moment
            anything on this box spawns processes in a loop, and a desktop widget on a
            short timer is enough to do it. For calibration, 50 MB has measured as
            little as six minutes here. Re-measure after any change to a polling
            component, with:

              journalctl --since -1h | grep -c 'audit: EXECVE'

            A recorder whose window is shorter than the time it takes to notice a
            problem answers no question. Six gigabytes on a 900 GB root is not a cost.
          '';
        };
      };

      config = lib.mkMerge [
        (lib.mkIf cfg.enable {
          security.auditd.enable = true; # also sets security.audit.enable (the kernel side)

          security.audit.rules = [
            # Buffer and failure handling. Drop events instead of stalling the machine
            # when the backlog fills; printk (not panic) on internal failure.
            "-b 8192"
            "--backlog_wait_time 0"
            "-f 1"

            # The forensic core: every program execution, both ABIs. execveat is named
            # alongside execve because audit matches on syscall NUMBER and these are two
            # of them (59 and 322): a rule listing only execve does not cover execveat at
            # all. That gap is the exact shape of fileless execution (memfd_create for an
            # anonymous in-memory image, then execveat against its descriptor), which is
            # the technique a recorder like this most needs to catch and the one an
            # attacker reaches for to avoid it. Free: execveat sees essentially no
            # legitimate use here, against execve's tens of thousands an hour.
            "-a always,exit -F arch=b64 -S execve,execveat -k exec"
            "-a always,exit -F arch=b32 -S execve,execveat -k exec"

            # Kernel module load/unload (rootkit-style tampering).
            "-a always,exit -F arch=b64 -S init_module,finit_module,delete_module -k modules"

            # Persistence surfaces, system side: writes/attribute changes only (-p wa).
            "-w /etc/systemd/system -p wa -k persist"
            "-w /etc/crontab -p wa -k persist"
            "-w /etc/cron.d -p wa -k persist"
            "-w /var/spool/cron -p wa -k persist"

            # Persistence surfaces, this user: autostart, user units, shell rc, npm config.
            # ~/.local/bin is here because the live alert units already watched it
            # (persistence.nix) but the recorder did not, so the one surface most
            # likely to receive a dropped binary had an alert and no forensic record.
            "-w ${home}/.config/autostart -p wa -k persist"
            "-w ${home}/.local/bin -p wa -k persist"
            "-w ${home}/.config/systemd/user -p wa -k persist"
            "-w ${home}/.bashrc -p wa -k persist"
            "-w ${home}/.zshrc -p wa -k persist"
            "-w ${home}/.profile -p wa -k persist"
            "-w ${home}/.npmrc -p wa -k persist"
          ];
        })

        (lib.mkIf lcfg.enable {
          assertions = [
            {
              assertion = cfg.enable;
              message = "my.security.auditd.laurel.enable requires my.security.auditd.enable.";
            }
          ];

          # Fix laurel's build: comment out the two UAPI includes dropped from linux 7.1
          # headers, mirroring upstream's own 0.8.0 fix. Only laurel references them, and
          # only in sockaddr.h (never in the Rust source), so no bindings are lost. Remove
          # this overlay once nixpkgs ships laurel > 0.8.0.
          nixpkgs.overlays = [
            (_final: prev: {
              laurel = prev.laurel.overrideAttrs (old: {
                postPatch = (old.postPatch or "") + ''
                  substituteInPlace src/sockaddr.h \
                    --replace-fail '#include <linux/caif/caif_socket.h>' '// caif_socket.h removed from linux uapi' \
                    --replace-fail '#include <linux/rose.h>' '// rose.h removed from linux uapi'
                '';
              });
            })
          ];

          # Register laurel as an audisp plugin. auditd's dispatcher runs it as root; it
          # reads events on stdin, enriches, then drops to the _laurel user per its config.
          security.auditd.plugins.laurel = {
            active = true;
            path = lib.getExe' pkgs.laurel "laurel";
            args = [
              "--config"
              "/etc/laurel/config.toml"
            ];
            format = "string";
          };

          # Minimal laurel config (0.7.x schema): read stdin, write rotated JSONL. Kept
          # small on purpose, fewer keys is fewer runtime-config failure modes.
          # read-users grants the operator account a read ACL on the logs laurel
          # creates, so Security Manager's audit surface (`security-manager events`) works
          # without sudo. Within the accepted posture: on this box user ~= root
          # (passwordless rebuild, on the record in the endpoint plan), so this leaks
          # nothing that was actually protected.
          environment.etc."laurel/config.toml".text = ''
            directory = "/var/log/laurel"
            user = "_laurel"
            read-users = [ "simmeringc" ]
            input = "stdin"
            statusreport-period = 0

            [auditlog]
            file = "audit.log"
            size = ${toString lcfg.rotateSize}
            generations = ${toString lcfg.generations}
          '';

          # The unprivileged user laurel drops to, and its log/state directory. The ACL
          # rule mirrors read-users for the future: the dir's DEFAULT ACL makes every
          # file laurel creates from now on operator-readable. (One line only:
          # tmpfiles dedupes by path, and its `a` lines do not glob, so files already
          # on disk cannot be fixed here; the oneshot below carries them.)
          users.users._laurel = {
            isSystemUser = true;
            group = "_laurel";
            description = "laurel audit event processor";
          };
          users.groups._laurel = { };
          systemd.tmpfiles.rules = [
            "d /var/log/laurel 0755 _laurel _laurel - -"
            "a+ /var/log/laurel - - - - u:simmeringc:rX,d:u:simmeringc:rX"
          ];

          # Migration shim until the next reboot: the RUNNING laurel still has the
          # pre-read-users config (auditd refuses manual restart, so a switch cannot
          # reload it) and laurel REPLACES its log ACLs on every rotation, wiping both
          # the dir-default inheritance and any one-time fixup within minutes under
          # build load. The path unit re-applies the operator ACL on every change in
          # the log dir; after a reboot laurel's own read-users does this itself and
          # this pair is removable.
          systemd.services.laurel-acl-migrate = {
            description = "Operator read ACL on pre-read-users laurel logs";
            wantedBy = [ "multi-user.target" ];
            serviceConfig = {
              Type = "oneshot";
              ExecStart = "${pkgs.bash}/bin/sh -c '${pkgs.acl}/bin/setfacl -m u:simmeringc:r /var/log/laurel/audit.log* 2>/dev/null || true'";
            };
          };
          systemd.paths.laurel-acl-migrate = {
            description = "Re-ACL laurel logs on rotation (pre-read-users laurel)";
            wantedBy = [ "multi-user.target" ];
            pathConfig.PathChanged = "/var/log/laurel";
          };
        })
      ];
    };
}
