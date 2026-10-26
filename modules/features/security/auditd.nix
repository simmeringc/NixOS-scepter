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
      home = config.my.user.home;
      user = config.my.user.name;
    in
    {
      options.my.security.auditd = {
        enable = lib.mkEnableOption "trimmed auditd forensic flight recorder (execve + persistence watches)";
        laurel.enable = lib.mkEnableOption "LAUREL audisp plugin (raw audit -> enriched JSON at /var/log/laurel)";
        laurel.rotateSize = lib.mkOption {
          type = lib.types.ints.positive;
          default = 256000000;
          description = ''
            Bytes per LAUREL log generation. With generations below, this is the LIVE
            window on the SSD -- the span you can grep without decompressing anything.
            It is no longer the whole retention budget: log-archive.nix compresses each
            completed day out to the archive directory before it ages out of here.
          '';
        };
        laurel.generations = lib.mkOption {
          type = lib.types.ints.positive;
          default = 56;
          description = ''
            Rotated LAUREL generations to keep on the SSD. 56 x 256 MB = ~14 GB, roughly
            the last three days live at the resting rate.

            The live window is a GREP CONVENIENCE, not the retention: log-archive.nix
            compresses every completed day nightly into its archive directory
            (~/nixos-logs on the SSD since 2026-09-03; the vault at
            /mnt/hdd-1/nixos-files/nixos-logs holds the days before that; both readable
            with `security-manager logs`), so shrinking this loses nothing that has
            survived a night. What the window MUST cover is the unarchived tail: today
            until the 03:01 run, times the slack for the two ways that goes wrong at once
            - a process-spawning storm multiplying the rate, and a night whose archive
            run failed to land.
            56 rides out either for days; 28 (~7 GB) was tried first and covered only a
            quiet today. The previous 112 (~28 GB, ~7 days live) predates the archive
            being verified; once it was, the live week bought little over the compressed
            one and the space was asked back.

            Size this by MEASUREMENT, not by feel. The window is not a duration, it is a
            process budget: execve dominates the stream, so it collapses the moment
            anything on this box spawns processes in a loop, and a desktop widget on a
            short timer is enough to do it. Re-measure after any change to a polling
            component, with:

              journalctl --since -1h | grep -c 'audit: EXECVE'

            Measured 2026-08-25: 51,437 execve/hour, 2.38 KB per LAUREL event, 165 MB/hour.
            Measured 2026-08-30: 107,256/hour, but with three interactive agent sessions
            and their diagnostics running; treat the 08-25 number as the resting rate.
            The old warning stands and the archive is what answers it now: the 2026-08-24
            breach sweep went looking for what TMOG did on 2026-08-22 and the pre-archive
            window had already deleted it. A recorder whose window is shorter than the
            time it takes to notice a problem answers no question - today that window is
            the archive's, not this one.
          '';
        };
      };

      config = lib.mkMerge [
        (lib.mkIf cfg.enable {
          security.auditd.enable = true; # also sets security.audit.enable (the kernel side)

          # auditd's OWN log file, OFF. Its shipped defaults are `write_logs = yes` with
          # `num_logs = 0`, and the man page is explicit that "if the number is < 2, logs
          # are not rotated" -- so merely enabling auditd starts an unbounded file that
          # nothing ever truncates. Nobody chose this; it is a default nobody overrode.
          #
          # Measured 2026-08-25: /var/log/audit/audit.log had reached 98.7 GiB since
          # 2026-08-08, growing 5.89 GiB/day, on course to fill the root filesystem (which
          # also carries /home and /nix) in about 66 days. It was 17x the size of LAUREL
          # and the journal combined, in the least useful format of the three, and nothing
          # read it. Archived to the vault at 42x (2.34 GiB) before being truncated.
          #
          # This setting governs DISK WRITING ONLY and does not touch the dispatcher, so
          # LAUREL is unaffected: it is auditd's child, fed events on stdin. `write_logs`
          # is also the documented replacement for the deprecated `log_format = NOLOG`,
          # whose entire purpose was "keep auditing, keep no file".
          #
          # Verified before flipping it that LAUREL is not a subset. Across a full
          # generation it captures every record type the kernel emits here: SYSCALL,
          # EXECVE, CWD, PATH, PROCTITLE, BPF, BPRM_FCAPS, SERVICE_START, SERVICE_STOP,
          # USER_ACCT, USER_START, USER_END, CRED_REFR, CRED_DISP. The package's own
          # `laurel2audit` converts its JSON back into native audit format, so ausearch
          # and aureport stay available from the archive whenever they are wanted.
          #
          # What genuinely goes: auditd's own DAEMON_START/DAEMON_END records, which it
          # writes in userspace rather than reading from the kernel. systemd already
          # journals auditd starting and stopping, so nothing ends up unobserved.
          security.auditd.settings.write_logs = false;

          # The dispatcher queue between auditd and its plugins. Default is 2000 (man 5
          # auditd.conf, which names exactly this symptom: "If you get messages in
          # syslog about events getting dropped, increase this value"). The boot burst
          # overruns it while laurel is still coming up -- the 2026-08-27 boot logged
          # two "queue to plugins is full - dropping event" at 8s uptime. (Laurel
          # discarded its stale state in the same second; adjacent, not known to be
          # related.) A dropped event is gone for good: it never reaches laurel, so it
          # never reaches the JSON the flight recorder is actually read from, while the
          # raw kernel-side backlog (-b 8192 above) was never the constraint.
          #
          # Sized for the burst, not the steady state, and the two costs are both the
          # man page's: memory for events held until the plugin drains them, and a
          # deeper queue holding more events that go unprocessed if auditd is
          # terminated -- the wrong end for a recorder, which is why this is 8192 and
          # not the 99999 the parser would take.
          security.auditd.settings.q_depth = 8192;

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

          # A watch on a path that does not exist aborts the whole rule load: auditctl
          # stops at the first error, so one missing directory left the recorder with NO
          # rules, execve included, and a red FAILED at every boot. A fresh home has none
          # of the four below (2026-09-03, the reinstall). Create them empty, owned by the
          # user, before the rules load; existing ones are left as they are. The HM-owned
          # .zshrc and .npmrc are not listed: tmpfiles must not touch a store symlink. The
          # same two directories are what the persistence alert (persistence.nix) watches,
          # and its unit failed on their absence for the same reason.
          # The parents are listed on purpose. tmpfiles creates a missing parent as root,
          # and on a fresh home at first boot ~/.config and ~/.local do not exist yet
          # (Home Manager makes them later, as the user): a root-owned ~/.config would
          # then fail every activation and login that writes there. Explicit, user-owned
          # parents first; existing ones are left as they are.
          systemd.tmpfiles.rules = [
            "d ${home}/.config 0755 ${user} users -"
            "d ${home}/.local 0755 ${user} users -"
            "d ${home}/.config/autostart 0755 ${user} users -"
            "d ${home}/.local/bin 0755 ${user} users -"
            "f ${home}/.bashrc 0644 ${user} users -"
            "f ${home}/.profile 0644 ${user} users -"
          ];
          systemd.services.audit-rules-nixos = {
            after = [ "systemd-tmpfiles-setup.service" ];
            wants = [ "systemd-tmpfiles-setup.service" ];
          };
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
            read-users = [ "${user}" ]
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
            "a+ /var/log/laurel - - - - u:${user}:rX,d:u:${user}:rX"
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
              ExecStart = "${pkgs.bash}/bin/sh -c '${pkgs.acl}/bin/setfacl -m u:${user}:r /var/log/laurel/audit.log* 2>/dev/null || true'";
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
