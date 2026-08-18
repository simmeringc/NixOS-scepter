# NixOS Manager (subsystems/nixos-management/2026-08-17_nixos-manager-plan.md): what this
# system is made of, and how to move between the states it has already been in.
#
# The boundary that defines it: Airlock owns change that has not happened yet (the flake
# lock bump, behind a candidate branch and a quarantine clock). This owns state that already
# exists. A generation is a fact about the past and belongs here; an update candidate never
# does. Neither application imports from the other. They share a design language written
# down in subsystems/app-design/quickshell/style-guide.md and nothing else.
#
# Four pieces, one concern (folder per README.md §6.2):
#   - nixos-manager.sh + main.sh, the CLI (beside this file): owns every collector and every
#     action; the GUI is a face, not a brain. Installed SYSTEM-wide so it resolves from
#     /run/current-system/sw/bin like airlock does, which is what a user unit can reach.
#   - this module: options, the declared config at /etc/nixos-manager/config.json, and the
#     weekly nix-index build that makes `nixos-manager locate` answerable.
#   - app/, the Quickshell window, symlinked out of store so QML edits need no rebuild.
#   - plugin/, the Noctalia bar capsule: current generation, whether the booted one still
#     matches it, and whether the app window is open. Same shape as airlock's plugin, and
#     `sc-`-prefixed for the same reason (plugin ids are a flat global namespace shared
#     with Noctalia's registry; see privacy-indicator.nix for the incident that taught it).
#     WHERE the capsule sits on the bar is not decided here: it is one of the five in
#     noctalia-bar-order.nix's declared run, so this module only ensures it exists.
{
  flake.modules.nixos.nixos-manager =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.nixos-management;

      nixos-manager = pkgs.writeShellApplication {
        name = "nixos-manager";
        runtimeInputs = [
          config.nix.package # path-info, flake metadata, why-depends
          pkgs.git # the one log call that resolves commit subjects
          pkgs.jq
          pkgs.coreutils
          pkgs.gnugrep
          pkgs.gnused
          pkgs.findutils
          pkgs.nvd # generation diffs
          pkgs.nh # the prune itself; see the plan on why the PREVIEW is ours
          pkgs.nix-tree # closure explorer, launched not reimplemented
        ]
        ++ lib.optional cfg.index.enable pkgs.nix-index;
        # sudo and the user's terminal resolve from the ambient PATH
        # (writeShellApplication prepends, not replaces). sudo is deliberately not a closure
        # dependency: the two commands that need it are interactive by design and the CLI
        # degrades to a clear error without it.
        text = builtins.readFile ./nixos-manager.sh + builtins.readFile ./main.sh;
      };
    in
    {
      options.my.nixos-management = {
        enable = lib.mkEnableOption "NixOS Manager: generations, store and flake inspection";

        flake = lib.mkOption {
          type = lib.types.str;
          default = "/home/simmeringc/nixos";
          description = ''
            Path to the flake repository. Used for two things: resolving each generation's
            recorded revision into a commit subject, and reading the lock file. A wrong path
            costs the commit column and the Flake page, nothing else.
          '';
        };

        gc.keep = lib.mkOption {
          type = lib.types.ints.positive;
          default = 20;
          description = ''
            Generations to keep regardless of age when pruning. This does NOT make pruning
            automatic: base/nix.nix leaves nix.gc.options empty on purpose so no timer ever
            deletes a generation. This is the floor the manual prune uses when you ask for it.
          '';
        };

        gc.keepDays = lib.mkOption {
          type = lib.types.ints.positive;
          default = 30;
          description = "Keep every generation built within this many days, on top of gc.keep.";
        };

        index.enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Build a weekly nix-index so `nixos-manager locate` can answer which package
            provides a given file. This is the only part of the tool that costs anything on a
            timer, which is why it has its own switch.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        environment.systemPackages = [ nixos-manager ];

        # Capture what this generation was built from, at every switch AND every boot (both
        # run activation). Without this a generation is only a git rev baked into an
        # immutable store path, and rewriting any commit message orphans it permanently:
        # see the long note above cmd_record_subjects for why a tag is the wrong answer.
        #
        # Cannot fail a switch: recording a commit subject is a nicety, and a rebuild that
        # died over one would be a real outage caused by a cosmetic feature. But it SAYS SO
        # when it fails rather than going quiet: the first version sent both streams to
        # /dev/null and a silent failure (git refusing the user-owned repo to root) looked
        # exactly like success for a whole switch cycle.
        system.activationScripts.nixosManagerSubjects = {
          deps = [ "var" ]; # /var/lib has to exist before we write into it
          text = ''
            ${nixos-manager}/bin/nixos-manager record-subjects >/dev/null \
              || echo "nixos-manager: record-subjects failed; generation subjects not captured" >&2
          '';
        };

        # Declared truth for the CLI, rendered from the options above so the tool and the
        # configuration cannot disagree. Same shape as /etc/airlock/config.json.
        environment.etc."nixos-manager/config.json".text = builtins.toJSON {
          inherit (cfg) flake;
          gcKeep = cfg.gc.keep;
          gcKeepDays = cfg.gc.keepDays;
        };
      };
    };

  flake.modules.homeManager.nixos-manager =
    {
      osConfig,
      config,
      pkgs,
      lib,
      ...
    }:
    let
      # Standard `or false` polarity for the standalone HM path (README.md §5.4).
      enabled = (osConfig.my.nixos-management.enable or false) && osConfig.my.roles.cli;
      onGraphical = osConfig.my.roles.graphical;
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";
      indexed = osConfig.my.nixos-management.index.enable or false;

      featureSrc = "${config.home.homeDirectory}/nixos/modules/features/base/nixos-manager";
      appSrc = "${featureSrc}/app";
      pluginSrc = "${featureSrc}/plugin";

      # Enable the plugin and make sure its bar widget exists exactly once. PRESENCE only:
      # unlike airlock's equivalent this does NOT pin a slot, because the capsule is one of
      # the five in noctalia-bar-order.nix's declared run and that module lifts it into place a
      # moment later. Appending rather than prepending keeps the two writes adjacent, so a
      # login does not visibly shuffle the bar. Same retry-and-merge contract as every other
      # writer of these app-managed files (README.md §6.3): wait for Noctalia to create them,
      # exit early when already correct, write through a temp file, give up quietly.
      enablePlugin = pkgs.writeShellApplication {
        name = "noctalia-enable-nixos-manager";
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
              if [ "$(jq -r '.states["sc-nixos-manager"].enabled // false' "$plugins" 2>/dev/null)" != "true" ]; then
                tmp="$(mktemp "$plugins.XXXXXX")"
                if jq '.states["sc-nixos-manager"] = ((.states["sc-nixos-manager"] // {}) + {enabled: true})' "$plugins" > "$tmp" 2>/dev/null; then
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
                    def me: .id == "plugin:sc-nixos-manager";
                    ([.bar.widgets.right[]?] | map(select(me)) | length == 1)
                    and ([.bar.widgets.left[]?, .bar.widgets.center[]?] | any(me) | not)
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    def me: .id == "plugin:sc-nixos-manager";
                    ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                       | map(select(me)) | .[0]) as $found
                    | ($found // {"id": "plugin:sc-nixos-manager"}) as $w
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
          (lib.mkIf indexed {
            # nix-locate needs an index, and building it means walking every package in
            # nixpkgs. Weekly, at low priority, with Persistent so a week spent powered off
            # is caught up rather than skipped. Not a system unit: the index lands in the
            # user's cache and only this user queries it.
            systemd.user.services.nix-index = {
              Unit.Description = "Build the nix-index database (nixos-manager locate)";
              Service = {
                Type = "oneshot";
                ExecStart = "${pkgs.nix-index}/bin/nix-index";
                Nice = 19;
                IOSchedulingClass = "idle";
              };
            };
            systemd.user.timers.nix-index = {
              Unit.Description = "Weekly nix-index rebuild";
              Timer = {
                OnCalendar = "weekly";
                Persistent = true;
                RandomizedDelaySec = "2h";
              };
              Install.WantedBy = [ "timers.target" ];
            };
          })

          (lib.mkIf onGraphical {
            # The app: a standalone Quickshell window over the CLI's JSON. Whole-dir
            # out-of-store symlink (README.md §6.3), because nothing writes into a quickshell
            # config dir, so per-file links buy nothing. QML edits go live on next launch
            # with no rebuild.
            home.packages = [ pkgs.quickshell ];
            xdg.configFile."quickshell/nixos-manager".source = config.lib.file.mkOutOfStoreSymlink appSrc;
            xdg.desktopEntries.nixos-manager = {
              name = "NixOS Manager";
              genericName = "System manager";
              comment = "Generations, store, flake inputs, and package lookup";
              exec = "nixos-manager gui";
              terminal = false;
              categories = [
                "System"
                "Settings"
              ];
            };
          })

          (lib.mkIf onNiri {
            # The Noctalia bar capsule. Per-FILE out-of-store symlinks, not a whole-dir one
            # like app/ above: Noctalia writes its own settings.json INTO a plugin directory,
            # so that directory has to stay writable (README.md §6.3, and the same split
            # airlock makes for the same reason). QML edits go live on shell restart.
            xdg.configFile."noctalia/plugins/sc-nixos-manager/manifest.json".source =
              config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/manifest.json";
            xdg.configFile."noctalia/plugins/sc-nixos-manager/Main.qml".source =
              config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/Main.qml";
            xdg.configFile."noctalia/plugins/sc-nixos-manager/BarWidget.qml".source =
              config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/BarWidget.qml";

            systemd.user.services.noctalia-nixos-manager = {
              Unit = {
                Description = "Enable the Noctalia NixOS Manager plugin (niri session)";
                PartOf = [ "noctalia-shell.service" ];
                After = [ "noctalia-shell.service" ];
                Requires = [ "noctalia-shell.service" ];
              };
              Install.WantedBy = [ "noctalia-shell.service" ];
              Service = {
                Type = "oneshot";
                RemainAfterExit = true;
                ExecStart = "${enablePlugin}/bin/noctalia-enable-nixos-manager";
              };
            };
          })
        ]
      );
    };
}
