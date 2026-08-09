# Airlock (update security plan Part 2, docs/security/update-security-plan_08-08-26.md):
# the update lifecycle. Nothing on this system updates itself; the OS changes at exactly
# one moment, the flake.lock bump, and Airlock is the vetting gate in front of it:
# weekly candidate branches (build-not-switch), nvd/nix-diff manifest, vulnxscan CVE
# scan, a headless-Claude triage pass, per-input quarantine clocks enforced at apply,
# and fwupd firmware as a second door that never shares the apply button.
#
# Three pieces, one concern (folder per README.md §6.2):
#   - airlock.sh, the CLI (beside this file): owns the whole pipeline; the GUI is a
#     face, not a brain. Installed SYSTEM-wide like privacy-status, because the
#     Noctalia bar (a systemd user service) resolves /run/current-system/sw/bin.
#   - this module: options, the declared policy as /etc/airlock/config.json, the
#     weekly Home Manager pull timer, fwupd.
#   - plugin/, the Noctalia review widget (U4): bar capsule with the pipeline state,
#     click panel with candidates and the Run-updates / Report / Apply actions.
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
        ];
        # sudo, nixos-rebuild and the user's `claude` CLI resolve from the ambient PATH
        # (writeShellApplication prepends, not replaces); claude is deliberately not a
        # closure dependency, and the CLI degrades to agent=skipped without it.
        text = builtins.readFile ./airlock.sh;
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
              (plan, 08-08): documented worm yank-latency is hours to days, so a week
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
        environment.etc."airlock/config.json".text = builtins.toJSON {
          inherit (cfg) flakeHost mainBranch;
          reportDir = "docs/security/airlock";
          agent = cfg.agent.enable;
          firmware = cfg.firmware.enable; # gates the CLI's fwupd queries (the client binary is always in its closure)
          whitelist = "docs/security/airlock/whitelist.csv"; # vulnxscan false-positive list, repo-relative
          quarantine = {
            unknownDays = cfg.quarantine.unknownDays;
            inputs =
              (lib.genAttrs cfg.quarantine.trustedInputs (_: cfg.quarantine.trustedDays))
              // cfg.quarantine.inputDays;
          };
        };

        # The firmware channel's daemon. Moved here from Part 1 Phase 1 (amended
        # 08-08): fwupd is an update channel, so it rides the Airlock doors.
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
      # Standard `or false` polarity for the standalone HM path (README.md §5.4).
      enabled = (osConfig.my.security.airlock.enable or false) && osConfig.my.roles.cli;
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";
      schedule = osConfig.my.security.airlock.schedule or "weekly";

      pluginSrc = "${config.home.homeDirectory}/nixos/modules/features/security/airlock/plugin";

      # Enable the plugin and ensure its bar widget sits in the right cluster exactly
      # once. Same jq-merge oneshot shape as privacy-indicator/backup-status, but
      # PRESENCE-based (insert at right[0] only when absent). This oneshot runs FIRST
      # in the deterministic placement chain (this -> backup-status ->
      # privacy-indicator, ordered by After= in those units, decided 08-09-26), so
      # the two [0]-pinners land in front and the final order every login is privacy
      # dot, backup, airlock, then the stock right-side widgets.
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
              if [ "$(jq -r '.states["airlock"].enabled // false' "$plugins" 2>/dev/null)" != "true" ]; then
                tmp="$(mktemp "$plugins.XXXXXX")"
                if jq '.states["airlock"] = ((.states["airlock"] // {}) + {enabled: true})' "$plugins" > "$tmp" 2>/dev/null; then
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
                    def me: .id == "plugin:airlock";
                    ([.bar.widgets.right[]?] | map(select(me)) | length == 1)
                    and ([.bar.widgets.left[]?, .bar.widgets.center[]?] | any(me) | not)
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    def me: .id == "plugin:airlock";
                    ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                       | map(select(me)) | .[0]) as $found
                    | ($found // {"id": "plugin:airlock"}) as $w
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
            systemd.user.timers.airlock-pull = {
              Unit.Description = "Airlock weekly update pull";
              Timer = {
                OnCalendar = schedule;
                Persistent = true; # catch up a cycle missed while powered off
                RandomizedDelaySec = "1h";
              };
              Install.WantedBy = [ "timers.target" ];
            };
          }

          (lib.mkIf onNiri {
            # U4, the GUI: per-FILE out-of-store symlinks (README.md §6.3; the plugin dir
            # must stay writable for Noctalia's settings.json), edits live on shell restart.
            xdg.configFile."noctalia/plugins/airlock/manifest.json".source =
              config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/manifest.json";
            xdg.configFile."noctalia/plugins/airlock/Main.qml".source =
              config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/Main.qml";
            xdg.configFile."noctalia/plugins/airlock/BarWidget.qml".source =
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
