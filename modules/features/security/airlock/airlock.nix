# Airlock (update security plan Part 2, subsystems/security/plans/2026-08-08_os-update-security-plan.md):
# the update lifecycle. Nothing on this system updates itself; the OS changes at exactly
# one moment, the flake.lock bump, and Airlock is the vetting gate in front of it:
# weekly candidate branches (build-not-switch), nvd/nix-diff manifest, vulnxscan CVE
# scan, a headless-Claude triage pass, per-input quarantine clocks enforced at apply,
# and fwupd firmware as a second door that never shares the apply button.
#
# Three pieces, one concern, foldered together:
#   - airlock.sh, the CLI (beside this file): owns the whole pipeline; the GUI is a
#     face, not a brain. Installed SYSTEM-wide like privacy-status, because the
#     Noctalia bar (a systemd user service) resolves /run/current-system/sw/bin.
#   - this module: options, the declared policy as /etc/airlock/config.json, the
#     weekly Home Manager pull timer, fwupd.
#   - plugin/, the Noctalia review widget (U4): bar capsule with the pipeline state,
#     click panel with candidates and the Run-updates / Report / Apply actions.
#
# The plugin id is `sc-`-prefixed: ids are a flat global namespace shared with
# Noctalia's registry, and an unprefixed one lets an upstream plugin of the same id
# claim it and offer an "update" that replaces this one. See privacy-indicator.nix.
{
  flake.modules.nixos.airlock =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.security.airlock;

      airlock = pkgs.writeShellApplication {
        name = "airlock";
        runtimeInputs = [
          config.nix.package # nix build / flake update / path-info / diff-closures
          pkgs.git
          pkgs.jq
          pkgs.coreutils
          pkgs.gnugrep
          pkgs.gnused
          pkgs.nvd # version manifest
          pkgs.nix-diff # recipe-layer diff (the two-line-rule surface)
          pkgs.sbomnix # vulnxscan + sbomnix
          pkgs.vulnix # vulnxscan backend: NixOS-native CVE feed
          pkgs.grype # vulnxscan backend: Anchore feed
          pkgs.osv-scanner # vulnxscan backend: OSV feed
          pkgs.libnotify # timer-run completion notifications
          pkgs.fwupd # fwupdmgr client (daemon comes from services.fwupd below)
          pkgs.procps # sysctl, for the suite's hardening spot-checks
          pkgs.iproute2 # ss, for the inbound surface's listening-socket table
        ];
        # sudo, nixos-rebuild and the user's `claude` CLI resolve from the ambient PATH
        # (writeShellApplication prepends, not replaces); claude is deliberately not a
        # closure dependency, and the CLI degrades to agent=skipped without it. The
        # suite collectors resolve usbguard / persistence-report / privacy-status / qs
        # the same ambient way: each is optional and its surface degrades honestly.
        # Composition order matters: airlock.sh (pipeline) + suite.sh (whole-posture
        # collectors) + main.sh (usage + dispatch, which must come last).
        text = builtins.readFile ./airlock.sh + builtins.readFile ./suite.sh + builtins.readFile ./main.sh;
      };
    in
    {
      options.my.security.airlock = {
        enable = lib.mkEnableOption "Airlock update pipeline (update security plan Part 2)";

        flakeHost = lib.mkOption {
          type = lib.types.str;
          default = "nixos";
          description = "nixosConfigurations attribute the pipeline builds and applies.";
        };

        mainBranch = lib.mkOption {
          type = lib.types.str;
          default = "main";
          description = "Branch candidates fork from and merge back into (the deployed baseline).";
        };

        schedule = lib.mkOption {
          type = lib.types.str;
          default = "weekly";
          description = "systemd OnCalendar expression for the unattended `airlock pull` timer.";
        };

        autoPull = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Arm the unattended weekly `airlock pull` timer. Off leaves the whole
            pipeline hand-callable (`airlock pull`) with nothing firing on its own;
            a host flips this off while the system is still being set up.
          '';
        };

        agent.enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Run the headless-Claude triage pass on every candidate (U2). The agent
            writes a verdict into the report; it never merges. Degrades to
            agent=skipped when the claude CLI is missing.
          '';
        };

        firmware.enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Enable fwupd and fold pending firmware into pull/status/report. Applying
            stays a separate deliberate door (airlock firmware-apply), because a
            generation rollback cannot roll back a BIOS.
          '';
        };

        quarantine = {
          trustedDays = lib.mkOption {
            type = lib.types.ints.unsigned;
            default = 7;
            description = ''
              Quarantine days for the trusted, heavily-watched inputs. 7 by decision
              (see the update-security plan): documented worm yank-latency is hours to days, so a week
              keeps nearly all the protection at half the staleness.
            '';
          };
          unknownDays = lib.mkOption {
            type = lib.types.ints.unsigned;
            default = 30;
            description = ''
              Quarantine days for any input NOT in trustedInputs/inputDays. Long on
              purpose: an unrecognized input is exactly the small-project,
              few-eyes, AUR-attack-shaped case.
            '';
          };
          trustedInputs = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [
              "nixpkgs"
              "home-manager"
              "flake-parts"
              "import-tree"
              "plasma-manager"
              "sops-nix"
            ];
            description = "Inputs that get trustedDays; everything else gets unknownDays.";
          };
          inputDays = lib.mkOption {
            type = lib.types.attrsOf lib.types.ints.unsigned;
            default = { };
            description = "Explicit per-input day overrides; wins over both defaults.";
          };
        };
      };

      config = lib.mkIf cfg.enable {
        environment.systemPackages = [ airlock ];

        # The declared quarantine policy the CLI enforces at apply time (U3). The CLI
        # falls back to $HOME/nixos for the repo path; everything else is pinned here.
        # The .suite section is the whole-posture declared truth for `airlock
        # overview`/`config` and the app: what the RUNNING system was configured
        # as, rendered at build from the sibling my.security.* options (attrByPath, so
        # a host without some sibling module still evaluates).
        environment.etc."airlock/config.json".text = builtins.toJSON {
          inherit (cfg) flakeHost mainBranch;
          # Repo-relative by requirement, not preference: reports are committed on
          # updates/<date> branches and addressed as `git show <branch>:<path>`, so they
          # must live inside the repo. Scoped to this feature directory (2026-08-23)
          # rather than the subsystems/ record, which holds the humans' investigation
          # runs; the leading underscore is for import-tree, which skips _-prefixed
          # paths, so nothing written here can ever enter the module eval.
          reportDir = "modules/features/security/airlock/_outputs";
          agent = cfg.agent.enable;
          firmware = cfg.firmware.enable; # gates the CLI's fwupd queries (the client binary is always in its closure)
          whitelist = "modules/features/security/airlock/_outputs/whitelist.csv"; # vulnxscan false-positive list, repo-relative
          quarantine = {
            unknownDays = cfg.quarantine.unknownDays;
            inputs =
              (lib.genAttrs cfg.quarantine.trustedInputs (_: cfg.quarantine.trustedDays))
              // cfg.quarantine.inputDays;
          };
          suite = {
            opensnitchMode = lib.attrByPath [ "my" "security" "opensnitch" "mode" ] "unknown" config;
            usbguardMode = lib.attrByPath [ "my" "security" "usbguard" "mode" ] "unknown" config;
            hardeningEnabled = lib.attrByPath [ "my" "security" "hardening" "enable" ] false config;
            laurelEnabled = lib.attrByPath [ "my" "security" "auditd" "laurel" "enable" ] false config;
            sopsEnabled = lib.attrByPath [ "my" "security" "sops" "enable" ] false config;
            ageKeyFile = lib.attrByPath [ "sops" "age" "keyFile" ] "" config;
            trustedDays = toString cfg.quarantine.trustedDays;
            # The inbound half of the network surface. Read straight from
            # networking.firewall rather than through attrByPath: unlike the my.security.*
            # siblings it is core NixOS and always evaluates. This is the declared opening
            # list; sec_firewall pairs it with the live listening sockets, and a port open
            # with nothing behind it (or a listener the firewall is covering) is exactly
            # the disagreement the app exists to show.
            firewall = {
              enabled = config.networking.firewall.enable;
              # Which backend actually carries the rules, so the app can name it
              # instead of hardcoding a label that goes stale the day this flips.
              backend = if config.networking.nftables.enable then "nftables" else "iptables";
              tcp = config.networking.firewall.allowedTCPPorts;
              udp = config.networking.firewall.allowedUDPPorts;
              trusted = config.networking.firewall.trustedInterfaces;
              ranges =
                map (r: {
                  inherit (r) from to;
                  proto = "tcp";
                }) config.networking.firewall.allowedTCPPortRanges
                ++ map (r: {
                  inherit (r) from to;
                  proto = "udp";
                }) config.networking.firewall.allowedUDPPortRanges;
            };
          };
        };

        # The firmware channel's daemon, owned HERE and not by Part 1: fwupd is an
        # update channel, so it rides the Airlock doors (the plan records the amendment).
        services.fwupd.enable = cfg.firmware.enable;
      };
    };

  flake.modules.homeManager.airlock =
    {
      osConfig,
      config,
      pkgs,
      lib,
      ...
    }:
    let
      # Standard `or false` polarity for the standalone HM path.
      enabled = (osConfig.my.security.airlock.enable or false) && osConfig.my.roles.cli;
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";
      onGraphical = osConfig.my.roles.graphical;
      schedule = osConfig.my.security.airlock.schedule or "weekly";
      autoPull = osConfig.my.security.airlock.autoPull or true;

      pluginSrc = "${config.home.homeDirectory}/nixos/modules/features/security/airlock/plugin";
      appSrc = "${config.home.homeDirectory}/nixos/modules/features/security/airlock/app";

      # Enable the plugin and ensure its bar widget sits in the right cluster exactly
      # once. Same jq-merge oneshot shape as privacy-indicator/backup-status, and
      # PRESENCE-based: it inserts at right[0] only when the widget is absent
      # everywhere, so a widget that already exists is never moved.
      #
      # PRESENCE ONLY. Airlock's capsule is a member of the QML apps
      # group (noctalia-apps-group/), and that module owns position and order. This
      # one still guarantees the widget exists, because a module has to make sense read
      # on its own and because the group's declaration should never be the only reason
      # a plugin is on the bar. The right[0] insert below is therefore just a landing
      # spot for a widget that has never existed; the group oneshot runs After= this
      # unit and lifts it into the run a moment later, and on every login after that
      # this oneshot finds it already present exactly once and exits without touching
      # anything.
      enablePlugin = pkgs.writeShellApplication {
        name = "noctalia-enable-airlock";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          plugins="$HOME/.config/noctalia/plugins.json"
          settings="$HOME/.config/noctalia/settings.json"

          # 1. Enable the plugin (merge-only; retried because Noctalia writes these
          # files on first run).
          for _ in $(seq 1 30); do
            if [ -f "$plugins" ]; then
              if [ "$(jq -r '.states["sc-airlock"].enabled // false' "$plugins" 2>/dev/null)" != "true" ]; then
                tmp="$(mktemp "$plugins.XXXXXX")"
                if jq '.states["sc-airlock"] = ((.states["sc-airlock"] // {}) + {enabled: true})' "$plugins" > "$tmp" 2>/dev/null; then
                  mv "$tmp" "$plugins"
                else
                  rm -f "$tmp"
                fi
              fi
              break
            fi
            sleep 1
          done

          # 2. Ensure the widget is present exactly once in the right cluster; insert
          # at right[0] only when absent everywhere.
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if jq -e '
                    def me: .id == "plugin:sc-airlock";
                    ([.bar.widgets.right[]?] | map(select(me)) | length == 1)
                    and ([.bar.widgets.left[]?, .bar.widgets.center[]?] | any(me) | not)
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    def me: .id == "plugin:sc-airlock";
                    ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                       | map(select(me)) | .[0]) as $found
                    | ($found // {"id": "plugin:sc-airlock"}) as $w
                    | .bar.widgets.right  = ([$w] + ((.bar.widgets.right // []) | map(select(me | not))))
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
            # U3 scheduler: unattended weekly pull as a user unit. User-level on purpose:
            # builds run fine as the user, and the agent pass needs the user's claude
            # credentials. By review day the candidate is already built, scanned, triaged,
            # and aging; the human part is reading and one button.
            # /run/current-system/sw/bin path because the CLI is a SYSTEM package the HM
            # layer cannot reference as a derivation (same resolution the Noctalia
            # plugins rely on).
            systemd.user.services.airlock-pull = {
              Unit.Description = "Airlock weekly update pull (candidate + build + scan + triage)";
              Service = {
                Type = "oneshot";
                ExecStart = "/run/current-system/sw/bin/airlock pull --notify";
                # Builds and scans; keep it out of the foreground's way like the
                # store-verify timer.
                Nice = 19;
                IOSchedulingClass = "idle";
              };
            };
            systemd.user.timers.airlock-pull = lib.mkIf autoPull {
              Unit.Description = "Airlock weekly update pull";
              Timer = {
                OnCalendar = schedule;
                Persistent = true; # catch up a cycle missed while powered off
                RandomizedDelaySec = "1h";
              };
              Install.WantedBy = [ "timers.target" ];
            };
          }

          (lib.mkIf onGraphical {
            # Airlock: a standalone Quickshell window over the suite's data
            # plane (`airlock overview/events --json`), launched by `airlock gui` or the
            # desktop entry. Whole-dir out-of-store symlink: unlike the
            # Noctalia plugin dir below, nothing writes into a quickshell config dir, so
            # per-file links buy nothing. QML edits go live on next launch, no rebuild.
            home.packages = [ pkgs.quickshell ];
            xdg.configFile."quickshell/airlock".source = config.lib.file.mkOutOfStoreSymlink appSrc;
            xdg.desktopEntries.airlock = {
              name = "Airlock";
              genericName = "Security suite";
              comment = "Security suite: updates, USB, network, audit, persistence, integrity";
              exec = "airlock gui";
              terminal = false;
              categories = [
                "System"
                "Security"
              ];
            };
          })

          (lib.mkIf onNiri {
            # U4, the GUI: per-FILE out-of-store symlinks (the plugin dir
            # must stay writable for Noctalia's settings.json), edits live on shell restart.
            xdg.configFile."noctalia/plugins/sc-airlock/manifest.json".source =
              config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/manifest.json";
            xdg.configFile."noctalia/plugins/sc-airlock/Main.qml".source =
              config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/Main.qml";
            xdg.configFile."noctalia/plugins/sc-airlock/BarWidget.qml".source =
              config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/BarWidget.qml";

            systemd.user.services.noctalia-airlock = {
              Unit = {
                Description = "Enable the Noctalia airlock plugin (niri session)";
                PartOf = [ "noctalia-shell.service" ];
                After = [ "noctalia-shell.service" ];
                Requires = [ "noctalia-shell.service" ];
              };
              Install.WantedBy = [ "noctalia-shell.service" ];
              Service = {
                Type = "oneshot";
                RemainAfterExit = true;
                ExecStart = "${enablePlugin}/bin/noctalia-enable-airlock";
              };
            };
          })
        ]
      );
    };
}
