# Disk Manager (subsystems/storage/2026-08-16_storage-health-plan.md): the one place that
# answers "is my data okay?".
#
# The plan opened by listing five signals and observing that one and a half of them existed:
# a backup ran (collected by Security Manager), the cloud copy is not rotting (timers existed, result
# surfaced nowhere), a file rotted on the archive disk (no scrub), the spinning disk is
# failing (nothing watched any disk at all), the vault is unlocked (no vault yet). This
# module and its CLI close the remaining three and a half.
#
# TWO DOCUMENTED POSITIONS ARE OVERRIDDEN HERE, BY DECISION, and both are worth
# stating plainly because the plan argues the other way at length.
#
#   1. "A separate application beside Security Manager" was REJECTED there: "Security Manager already has a
#      Vault page and a data plane; this is a section, not a program." It is a program.
#      What changed the answer is scope: the surface that exists now is not a backup panel
#      but every disk in the machine, their SMART records, their fill levels, the LUKS
#      state, the scrub history, the snapshot browser, and the disk utilities. That is a
#      concern of its own, and it sits beside a file manager rather than inside a security
#      suite. Security Manager owns the security posture; this owns the disks.
#
#   2. "Rebuild Backrest's restore browser natively" was REJECTED there as "the expensive
#      half, and the half where a custom UI loses to Dolphin over a restic mount". That
#      judgment is kept, not reversed: the Snapshots page does NOT reimplement a file
#      browser. It lists snapshots and then hands the mount to Dolphin, which is exactly
#      what the plan recommended. What is rebuilt is Backrest's PLACE - one surface for
#      browsing and restoring - without its web server, its user-readable credential, or
#      its blindness to everything outside restic's model.
#
# Five pieces, one concern, foldered together:
#   - disk-manager.sh + main.sh, the CLI (beside this file): every collector and every
#     action. The GUI is a face, not a brain. Installed SYSTEM-wide so it resolves from
#     /run/current-system/sw/bin, which is what a Noctalia user service can reach.
#   - this module: options, /etc/disk-manager/config.json, smartd, and the two timers.
#   - app/, the Quickshell window, symlinked out of store so QML edits need no rebuild.
#   - plugin/, the Noctalia bar capsule.
#   - ../file-manager/, the swappable slot holding whichever file manager the Snapshots page
#     hands its mount to (dolphin.nix today), which is why the two sit under one `storage/`
#     rather than in two folders that would each have to explain the other.
#
# WHY `storage/` AND NOT `file-management/`:
# file management describes half of what is here. SMART counters, LUKS state and a restic
# repository are not file management, and the README had already reserved `storage/` for
# disko and impermanence. Two disk-shaped folders at the same level was the actual mistake;
# this is the one folder both of them, and those two when they land, belong in.
#
# WHY THE COLLECTOR IS A ROOT TIMER AND NOT A SHELL-OUT. smartctl, `btrfs scrub status` and
# every restic repo need root; the app runs as the user. Every process the app spawns is an
# execve record in the LAUREL flight recorder Security Manager displays, and Security Manager's own collectors
# were once measured at 437 execs per snapshot. One periodic root process writing a
# world-readable JSON file keeps the privilege out of the UI and keeps the poll cheap: the
# app's own read is measured at 15 execve once the file exists. See the header of
# disk-manager.sh for the full measurement and for what the collector itself spawns.
#
# THE PLUGIN ID IS `sc-`-PREFIXED. Ids are a flat global namespace shared with Noctalia's
# registry, and an unprefixed one lets an upstream plugin of the same id claim it and offer
# an "update" that replaces this one. See privacy-indicator.nix for the incident.
{
  flake.modules.nixos.disk-manager =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.storage.diskManager;
      vault = config.my.services.mediaVault;
      restic = config.my.services.restic;

      # The declared repo list, derived from the GENERATED restic config rather than from
      # this module's own idea of it, so the tool and the backup layer cannot disagree
      # about which jobs exist. restic.nix builds its job set in a let-binding that is not
      # readable from here; services.restic.backups is the result of it and is.
      #
      # The bucket is recovered from the repository URL (s3:<endpoint>/<bucket>) rather
      # than restated, for the same reason.
      repos = lib.mapAttrsToList (name: job: {
        inherit name;
        bucket = lib.last (lib.splitString "/" job.repository);
        unit = "restic-backups-${name}";
        verifyUnit = "restic-verify-${name}";
        inherit (job) paths;
        envFile = job.environmentFile;
        # An empty pruneOpts is what makes the hdd1 repo an archive: the nixpkgs module then
        # emits no forget command at all. Surfaced so the app can say "never pruned, kept
        # forever" rather than leaving the operator to infer it. See the vault plan.
        pruned = job.pruneOpts != [ ];
        # The schedule and policy, for the Pipeline page. Same sourcing rule as the bucket
        # above: read from the generated config, never restated, so the page cannot drift
        # from what the timers actually do.
        schedule = job.timerConfig.OnCalendar or "";
        prune = job.pruneOpts;
        verifySchedule = config.systemd.timers."restic-verify-${name}".timerConfig.OnCalendar or "";
        # The verify subset lives only inside the generated verify script (restic.nix builds
        # it in a let-binding this module cannot see), so it is recovered from the script
        # text. A no-match is null and the page says "unknown" rather than guessing.
        verifySubset =
          let
            m = builtins.match ".*--read-data-subset=([^ \n]+).*" (
              config.systemd.services."restic-verify-${name}".script or ""
            );
          in
          if m == null then null else builtins.head m;
      }) config.services.restic.backups;

      # Key MATERIAL the storage stack depends on, as id -> path pairs for the collector to
      # stat. PATHS ONLY, and the collector reads nothing but existence, owner, mode and
      # mtime. The inventory itself - what each key protects, where its off-machine copy
      # lives, what a roll takes - is app copy (KeysPage.qml), because it is prose about
      # this design rather than configuration. Entries here are only the ones with a file
      # on this machine; the Bitwarden-resident ones (LUKS passphrase, B2 master key) have
      # nothing to stat and live in the page alone.
      keyFiles =
        lib.optional ((config.sops.age.keyFile or null) != null) {
          id = "age";
          file = config.sops.age.keyFile;
        }
        ++ lib.optional (config.sops.secrets ? "restic/password") {
          id = "restic-password";
          file = config.sops.secrets."restic/password".path;
        }
        ++ map (r: {
          id = "b2-${r.name}";
          file = r.envFile;
        }) repos
        ++ lib.optional (config.sops.secrets ? "vault/keyfile") {
          id = "luks-keyfile";
          file = config.sops.secrets."vault/keyfile".path;
        }
        ++ lib.optional (cfg.luksHeaderBackup != null) {
          id = "luks-header";
          file = cfg.luksHeaderBackup;
        };

      disk-manager = pkgs.writeShellApplication {
        name = "disk-manager";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils # df, mktemp, chmod, seq, sha256sum, base64
          pkgs.findutils # find, for the restore test's samples and its retention prune
          pkgs.diffutils # diff -r, the subtree half of the restore test
          pkgs.procps # pgrep, to refuse to unlock a repository restic is writing to
          pkgs.gnugrep
          pkgs.gnused
          pkgs.gawk # the scrub-status and df parsers
          pkgs.util-linux # lsblk, mountpoint, runuser
          pkgs.smartmontools # the SMART half of the collector, and selftest
          pkgs.btrfs-progs # scrub status and scrub start
          pkgs.cryptsetup # LUKS state for the vault card
          pkgs.restic # snapshots, mount, restore: the Backrest replacement
          pkgs.fuse # fusermount, to clean up a browse mount on the way out
          pkgs.lsof # names what is holding the vault open when a lock fails
          pkgs.psmisc # fuser, the fallback when lsof is unhelpful
          pkgs.systemd # systemctl, systemd-escape
        ];
        # dolphin, niri and qs resolve from the ambient PATH (writeShellApplication
        # prepends, not replaces) and are deliberately NOT closure dependencies: dolphin is
        # a user package so the CLI must not pin a second copy of it into the system
        # closure, and the degradation is honest - `browse` still mounts the snapshot and
        # prints the path, it just does not open a window.
        text =
          builtins.readFile ./disk-manager.sh
          + builtins.readFile ./restore-test.sh
          + builtins.readFile ./main.sh;
      };
    in
    {
      options.my.storage.diskManager = {
        enable = lib.mkEnableOption ''
          the Disk Manager: SMART, fill levels, the vault's LUKS and scrub state, restic
          job health, and a snapshot browser that hands its mount to the file manager
        '';

        smart.enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Run smartd, with a short self-test daily and a long one weekly.

            On by default because the alternative is what the storage-health plan found:
            nothing on this machine watched any disk. The WD Blue is the only mechanical
            device here and the only one whose failure mode announces itself in advance,
            which is worth nothing if nobody is listening for it.
          '';
        };

        smart.wall = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Also shout to every terminal when smartd sees a problem, on top of the app's
            on-screen surface. A dying disk should not wait to be looked at.

            Deliberately NOT notifications.systembus-notify, whose own option documentation
            warns that it lets any local user spam the session. The application covers the
            same ground without that.
          '';
        };

        collectInterval = lib.mkOption {
          type = lib.types.str;
          default = "15min";
          description = ''
            How often the root collector rewrites /run/disk-manager/health.json.

            Fifteen minutes because nothing it watches moves faster: SMART counters change
            over months, a scrub runs monthly, and a mount that just changed is visible in
            the app's own action feedback. Shortening this buys nothing and every tick is
            an audit record.
          '';
        };

        snapshots.enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Refresh the cached snapshot list from the repositories on a daily timer.

            Separate from the main collector and much slower, because this one talks to
            Backblaze: it needs the network, the repo password and a bucket key. The app
            renders the cache with its age stated rather than fetching per poll, which
            would be both slow and a standing egress bill.
          '';
        };

        snapshots.schedule = lib.mkOption {
          type = lib.types.str;
          default = "daily";
          description = "systemd OnCalendar expression for the snapshot-list refresh.";
        };

        luksHeaderBackup = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = "/home/simmeringc/luks-header-hdd-1_2026-08-17.img";
          description = ''
            Path of the vault's LUKS header backup image, so the Keys page can report
            whether it still exists. The header is the one artifact in the whole design
            that cannot be recovered from when it is lost (vault plan, M1), which makes
            its continued presence worth watching. Presence only: nothing ever reads it.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        # smartmontools and restic are here so the Tools page is not lying. Both are already
        # in this system's closure (smartd runs one, services.restic the other) and both were
        # reachable only from INSIDE the disk-manager wrapper, via runtimeInputs - so the
        # page showed them present with a live button while `smartctl` in a terminal was
        # command-not-found. Two fixes were needed and this is the second: the presence check
        # now asks what the USER can run (user_has in disk-manager.sh), and these two are
        # installed so the answer is yes.
        #
        # Same precedent as services/media-vault.nix, which installs cryptsetup and
        # btrfs-progs system-wide because they are "wanted by hand" rather than because
        # anything in the module needs them on PATH. A disk tool that tells you to open a
        # terminal owes you the tool.
        environment.systemPackages = [
          disk-manager
          pkgs.smartmontools
          pkgs.restic
        ];

        # Declared truth for the CLI, rendered from the options above so the tool and the
        # configuration cannot disagree. Same shape as /etc/security-manager/config.json.
        #
        # PATHS TO SECRETS, NEVER SECRETS. The repo password and the B2 keys stay in their
        # root-only sops files; this file records where they are, which is why it is safe
        # world-readable and why every command that follows one of these paths needs root.
        environment.etc."disk-manager/config.json".text = builtins.toJSON {
          vaultEnabled = vault.enable;
          vaultMount = vault.mountPoint;
          vaultMapper = vault.mapperName;
          vaultLuksUuid = vault.luksUuid;
          s3Endpoint = restic.s3Endpoint;
          resticPasswordFile =
            if config.sops.secrets ? "restic/password" then
              config.sops.secrets."restic/password".path
            else
              "/run/secrets/restic/password";
          inherit repos;
          keys = keyFiles;
          # Cadences for the Pipeline page, read from the options that drive the timers.
          collectInterval = cfg.collectInterval;
          snapshotsSchedule = cfg.snapshots.schedule;
          scrubSchedule = if vault.enable then config.services.btrfs.autoScrub.interval else "";
        };

        # The runtime directory the collector writes into. tmpfiles rather than a unit's
        # RuntimeDirectory=, because two different units write here and a oneshot's
        # RuntimeDirectory is torn down when it exits, which would delete the file it just
        # wrote unless every writer remembered RuntimeDirectoryPreserve.
        systemd.tmpfiles.rules = [ "d /run/disk-manager 0755 root root -" ];

        systemd.services.disk-manager-collect = {
          description = "Collect disk health (SMART, scrub, LUKS, restic units)";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${disk-manager}/bin/disk-manager collect --quiet";
            # /var/lib/disk-manager, for the scrub history. The only state this application
            # keeps across a reboot, and it is here because a monthly check whose result
            # only lives in /run and in a journal that rotates inside a day is a check
            # nobody can ever look back on.
            StateDirectory = "disk-manager";
            StateDirectoryMode = "0755";
            # Keep it out of the foreground's way, like the store-verify timer. smartctl
            # wakes a sleeping disk, which is the one cost here worth being polite about.
            Nice = 19;
            IOSchedulingClass = "idle";
          };
        };

        systemd.timers.disk-manager-collect = {
          description = "Periodic disk health collection";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            # Run once shortly after boot so the app has something to show on the first
            # login, then on the interval.
            OnBootSec = "2min";
            OnUnitActiveSec = cfg.collectInterval;
            # No Persistent: this writes to /run, so a missed tick has nothing to catch up.
            # The next one is a full snapshot regardless.
          };
        };

        systemd.services.disk-manager-snapshots = lib.mkIf cfg.snapshots.enable {
          description = "Refresh the cached restic snapshot list";
          # Pointless without a route to Backblaze, and a failure here is noise rather than
          # information.
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${disk-manager}/bin/disk-manager snapshots --refresh";
            StandardOutput = "null"; # the list is written to the cache, not to the journal
            Nice = 19;
            IOSchedulingClass = "idle";
            CacheDirectory = "disk-manager-restic";
          };
        };

        systemd.timers.disk-manager-snapshots = lib.mkIf cfg.snapshots.enable {
          description = "Daily restic snapshot-list refresh";
          wantedBy = [ "timers.target" ];
          timerConfig = {
            OnCalendar = cfg.snapshots.schedule;
            Persistent = true; # a day powered off should still refresh once on return
            RandomizedDelaySec = "30m";
          };
        };

        # `restic mount --allow-other` is what lets the desktop session read a FUSE mount
        # the root browse process owns. Without this, fuse refuses the flag and the mount
        # is visible only to root, which makes the whole restore path useless from a file
        # manager. The exposure is bounded: allow_other only matters for mounts that ask
        # for it, and the only thing on this machine that does is a snapshot browse the
        # operator started a moment ago.
        programs.fuse.userAllowOther = true;

        # ---- S0 of the storage-health plan: the sensor that did not exist -------------
        #
        # `services.btrfs.autoScrub` is the other half of S0 and is NOT here: it belongs to
        # the disk it scrubs and is already declared in services/media-vault.nix, scoped to
        # that mount. Enabling it again here would be a second, unscoped copy.
        # RESOLVING A TIE THIS MODULE CREATES. nixpkgs' smartd module sets
        # `services.systembus-notify.enable = mkDefault false` (it is off unless smartd's
        # own systembus-notify notifier is asked for), and base/earlyoom.nix's module sets
        # it `mkDefault true` on a graphical host so an OOM kill is never silent. Two
        # mkDefaults at equal priority with different values do not resolve; they abort the
        # build with "conflicting definition values". So enabling smartd broke the build
        # until this line arbitrated, at normal priority, which beats both.
        #
        # TRUE, because earlyoom is the module that actually wants it and it was already
        # running on this host before any of this existed. Nothing new is being turned on.
        #
        # This is NOT the storage-health plan's rejected option. That warning was against
        # routing SMARTD's alerts through systembus-notify, whose own documentation notes it
        # lets any local user spam the session; `services.smartd.notifications.systembus-notify`
        # stays off, and smartd shouts through `wall` plus this app instead. What is enabled
        # here is the transport earlyoom uses, not a new channel for disk alerts.
        #
        # Self-cleaning: it lives inside this module's mkIf, so disabling the Disk Manager
        # removes both the smartd definition and this arbitration together, and earlyoom's
        # mkDefault takes over again unopposed.
        services.systembus-notify.enable = lib.mkIf cfg.smart.enable true;

        services.smartd = lib.mkIf cfg.smart.enable {
          enable = true;
          autodetect = true;

          # `wall` and nothing else. See the arbitration comment above for why
          # notifications.systembus-notify is deliberately left off.
          notifications.wall.enable = cfg.smart.wall;

          defaults.monitored = lib.concatStringsSep " " [
            # -a is the standard set: health, all attributes, error and self-test logs,
            # plus tracking on 197 (pending sectors) and 198 (offline uncorrectable), which
            # are two of the four the plan names as the ones that matter. 5 (reallocated)
            # and 187 (reported uncorrectable) come along in the attribute table and are
            # what the app renders.
            "-a"
            # Automatic offline data collection and attribute autosave: both are the drive
            # keeping its own record current between tests.
            "-o on"
            "-S on"
            # Short test daily at 02:00, long test Saturdays at 03:00. The long one reads
            # the whole surface, which on the 4 TB disk is hours, so it gets the night with
            # nothing else scheduled against it.
            "-s (S/../.././02|L/../../6/03)"
          ];
        };
      };
    };

  flake.modules.homeManager.disk-manager =
    {
      osConfig,
      config,
      pkgs,
      lib,
      ...
    }:
    let
      # Standard `or false` polarity for the standalone HM path.
      enabled = (osConfig.my.storage.diskManager.enable or false) && osConfig.my.roles.graphical;
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      featureSrc = "${config.home.homeDirectory}/nixos/modules/features/storage/disk-manager";
      appSrc = "${featureSrc}/app";
      pluginSrc = "${featureSrc}/plugin";

      # Enable the plugin and make sure its bar widget exists exactly once. PRESENCE only,
      # never a position: the capsule belongs in noctalia-bar-order.nix's applications group
      # (the run that ends ... Workspace Layout | NixOS Manager), and that module owns the
      # order. This one still guarantees the widget EXISTS, because a module has to make
      # sense read on its own and the group's declaration should never be the only reason a
      # plugin is on the bar.
      #
      # Until it is added to that run it lands at the end of the right cluster, which is
      # correct-but-not-final: it is on the bar and it works, it just sits with the system
      # controls rather than with its siblings.
      #
      # Same retry-and-merge contract as every other writer of these app-managed files:
      # wait for Noctalia to create them, exit early when already correct,
      # write through a temp file, give up quietly if they never appear.
      enablePlugin = pkgs.writeShellApplication {
        name = "noctalia-enable-disk-manager";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          plugins="$HOME/.config/noctalia/plugins.json"
          settings="$HOME/.config/noctalia/settings.json"

          # 1. Enable the plugin (merge-only; retried because Noctalia writes these files
          # on first run). Read at shell start, so on a fresh machine the widget may only
          # render after the first restart, once plugins.json has persisted enabled=true.
          for _ in $(seq 1 30); do
            if [ -f "$plugins" ]; then
              if [ "$(jq -r '.states["sc-disk-manager"].enabled // false' "$plugins" 2>/dev/null)" != "true" ]; then
                tmp="$(mktemp "$plugins.XXXXXX")"
                if jq '.states["sc-disk-manager"] = ((.states["sc-disk-manager"] // {}) + {enabled: true})' "$plugins" > "$tmp" 2>/dev/null; then
                  mv "$tmp" "$plugins"
                else
                  rm -f "$tmp"
                fi
              fi
              break
            fi
            sleep 1
          done

          # 2. Ensure the widget is in the right cluster exactly once, and nowhere else.
          # Its existing object (with any settings Noctalia has written into it) is carried
          # across rather than replaced.
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if jq -e '
                    def me: .id == "plugin:sc-disk-manager";
                    ([.bar.widgets.right[]?] | map(select(me)) | length == 1)
                    and ([.bar.widgets.left[]?, .bar.widgets.center[]?] | any(me) | not)
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    def me: .id == "plugin:sc-disk-manager";
                    ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                       | map(select(me)) | .[0]) as $found
                    | ($found // {"id": "plugin:sc-disk-manager"}) as $w
                    | .bar.widgets.right  = (((.bar.widgets.right // []) | map(select(me | not))) + [$w])
                    | .bar.widgets.left   = ((.bar.widgets.left   // []) | map(select(me | not)))
                    | .bar.widgets.center = ((.bar.widgets.center // []) | map(select(me | not)))
                  ' "$settings" > "$tmp" 2>/dev/null; then
                mv "$tmp" "$settings"
                exit 0
              fi
              rm -f "$tmp"
            fi
            sleep 1
          done
          exit 0
        '';
      };
    in
    {
      config = lib.mkIf enabled (
        lib.mkMerge [
          {
            # The app: a standalone Quickshell window over the CLI's JSON. Whole-dir
            # out-of-store symlink, because nothing writes into a
            # quickshell config dir, so per-file links buy nothing. QML edits go live on
            # next launch with no rebuild.
            home.packages = [ pkgs.quickshell ];
            xdg.configFile."quickshell/disk-manager".source = config.lib.file.mkOutOfStoreSymlink appSrc;
            xdg.desktopEntries.disk-manager = {
              name = "Disk Manager";
              genericName = "Disk and backup manager";
              comment = "Drive health, encryption, backups, and snapshot restore";
              exec = "disk-manager gui";
              terminal = false;
              categories = [
                "System"
                "Filesystem"
              ];
            };
          }

          (lib.mkIf onNiri {
            # The Noctalia bar capsule. Per-FILE out-of-store symlinks, not a whole-dir one
            # like app/ above: Noctalia writes its own settings.json INTO a plugin
            # directory, so that directory has to stay writable (the same split
            # security-manager makes, for the same reason). QML edits go live on shell
            # restart.
            xdg.configFile."noctalia/plugins/sc-disk-manager/manifest.json".source =
              config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/manifest.json";
            xdg.configFile."noctalia/plugins/sc-disk-manager/Main.qml".source =
              config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/Main.qml";
            xdg.configFile."noctalia/plugins/sc-disk-manager/BarWidget.qml".source =
              config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/BarWidget.qml";

            systemd.user.services.noctalia-disk-manager = {
              Unit = {
                Description = "Enable the Noctalia Disk Manager plugin (niri session)";
                PartOf = [ "noctalia-shell.service" ];
                After = [ "noctalia-shell.service" ];
                Requires = [ "noctalia-shell.service" ];
              };
              Install.WantedBy = [ "noctalia-shell.service" ];
              Service = {
                Type = "oneshot";
                RemainAfterExit = true;
                ExecStart = "${enablePlugin}/bin/noctalia-enable-disk-manager";
              };
            };
          })
        ]
      );
    };
}
