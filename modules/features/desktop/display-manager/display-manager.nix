# Display Manager (subsystems/display-management/2026-08-18_display-manager-design.md):
# the outputs. What panels exist, where they sit, what they show (color, brightness),
# and who else is watching them (streams). The fifth Quickshell application.
#
# Three pieces, one concern (folder per README.md §6.2):
#   - display-manager.sh + main.sh, the CLI (beside this file): owns every read and
#     every action; the GUI is a face, not a brain. Installed SYSTEM-wide like the
#     other app CLIs, because the Noctalia bar (a systemd user service) resolves
#     /run/current-system/sw/bin.
#   - this module: the option, the declared display roles as
#     /etc/display-manager/config.json, the packaging, the plugin enablement.
#   - app/ and plugin/, the Quickshell window and the Noctalia bar capsule.
#
# The plugin id is `sc-`-prefixed: ids are a flat global namespace shared with
# Noctalia's registry, and an unprefixed one lets an upstream plugin of the same id
# claim it and offer an "update" that replaces this one. See privacy-indicator.nix.
{
  flake.modules.nixos.display-manager =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.desktop.displayManager;

      displayManager = pkgs.writeShellApplication {
        name = "display-manager";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
          pkgs.gawk
          pkgs.gnugrep
          pkgs.gnused
          pkgs.ddcutil # brightness/contrast over I2C (VCP 0x10/0x12, nothing else)
        ];
        # niri, systemctl, xdg-open and qs resolve from the ambient PATH on purpose:
        # each belongs to the running session (niri's socket, the user's systemd, the
        # desktop's opener, the HM-installed quickshell), and the CLI degrades
        # honestly without them - collectors report "did not answer" rather than
        # dying. Composition order matters: collectors + actions first, then main.sh
        # (usage + dispatch, which must come last).
        text = builtins.readFile ./display-manager.sh + builtins.readFile ./main.sh;
      };
    in
    {
      options.my.desktop.displayManager = {
        enable = lib.mkEnableOption "Display Manager (outputs, color, brightness, streaming - the fifth Quickshell app)";

        primary = lib.mkOption {
          type = lib.types.str;
          default = "DP-3";
          description = "The desk output; snap places other outputs against its right edge.";
        };

        roles = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = {
            "DP-3" = "primary";
            "DP-1" = "parking";
            "DP-2" = "stream";
          };
          description = ''
            What each connector is for. An output not in this list renders as
            "unknown" and grades warn (design doc D6, the TV-hotplug case).
          '';
        };

        expectedModes = lib.mkOption {
          type = lib.types.attrsOf (lib.types.listOf lib.types.int);
          default = {
            "DP-2" = [
              3456
              2234
            ];
          };
          description = ''
            Modes a forced connector should be running. A connector at any other
            mode is flagged `fallback` - the missing-dummy-plug signal.
          '';
        };

        parking = lib.mkOption {
          type = lib.types.attrsOf (lib.types.listOf lib.types.int);
          default = {
            "DP-1" = [
              20000
              20000
            ];
            "DP-2" = [
              20000
              22000
            ];
          };
          description = "Far-corner coordinates `park` returns an output to, out of pointer reach.";
        };

        ddcDisplays = lib.mkOption {
          type = lib.types.attrsOf lib.types.int;
          default = {
            "DP-3" = 8;
          };
          description = ''
            Outputs that answer DDC, by I2C bus number (ddcutil detect). Only these
            are ever probed: a mute display costs seconds of retries per attempt.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        environment.systemPackages = [ displayManager ];

        # The declared display truth the CLI and app read, rendered at build so the
        # tool and the configuration cannot disagree. clampEnabled via attrByPath so
        # a host without the srgb-clamp module still evaluates.
        environment.etc."display-manager/config.json".text = builtins.toJSON {
          inherit (cfg)
            primary
            roles
            expectedModes
            parking
            ddcDisplays
            ;
          clampEnabled = lib.attrByPath [ "my" "desktop" "niri" "srgbClamp" "enable" ] false config;
        };
      };
    };

  flake.modules.homeManager.display-manager =
    {
      osConfig,
      config,
      pkgs,
      lib,
      ...
    }:
    let
      # Standard `or false` polarity for the standalone HM path (README.md §5.4).
      enabled = (osConfig.my.desktop.displayManager.enable or false) && osConfig.my.roles.graphical;
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      pluginSrc = "${config.home.homeDirectory}/nixos/modules/features/desktop/display-manager/plugin";
      appSrc = "${config.home.homeDirectory}/nixos/modules/features/desktop/display-manager/app";

      # Enable the plugin and ensure its bar widget exists exactly once. Same
      # jq-merge oneshot shape as the airlock/wslayout/nixos-manager plugins, and
      # PRESENCE-based: it inserts at right[0] only when the widget is absent
      # everywhere; noctalia-bar-order.nix owns the order and lifts it into the
      # applications group a moment later.
      enablePlugin = pkgs.writeShellApplication {
        name = "noctalia-enable-display-manager";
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
              if [ "$(jq -r '.states["sc-display-manager"].enabled // false' "$plugins" 2>/dev/null)" != "true" ]; then
                tmp="$(mktemp "$plugins.XXXXXX")"
                if jq '.states["sc-display-manager"] = ((.states["sc-display-manager"] // {}) + {enabled: true})' "$plugins" > "$tmp" 2>/dev/null; then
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
                    def me: .id == "plugin:sc-display-manager";
                    ([.bar.widgets.right[]?] | map(select(me)) | length == 1)
                    and ([.bar.widgets.left[]?, .bar.widgets.center[]?] | any(me) | not)
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    def me: .id == "plugin:sc-display-manager";
                    ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                       | map(select(me)) | .[0]) as $found
                    | ($found // {"id": "plugin:sc-display-manager"}) as $w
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
            # The window: a standalone Quickshell instance over `display-manager
            # overview --json`, launched by `display-manager gui` or the desktop
            # entry. Whole-dir out-of-store symlink (README.md §6.3): nothing writes
            # into a quickshell config dir, so per-file links buy nothing. QML edits
            # go live on next launch, no rebuild.
            home.packages = [ pkgs.quickshell ];
            xdg.configFile."quickshell/display-manager".source = config.lib.file.mkOutOfStoreSymlink appSrc;
            xdg.desktopEntries.display-manager = {
              name = "Display Manager";
              genericName = "Display control panel";
              comment = "Outputs, placement, color, brightness, and the Moonlight stream";
              exec = "display-manager gui";
              terminal = false;
              categories = [
                "System"
                "Settings"
              ];
            };
          }

          (lib.mkIf onNiri {
            # The bar capsule: per-FILE out-of-store symlinks (README.md §6.3; the
            # plugin dir must stay writable for Noctalia), edits live on shell restart.
            xdg.configFile."noctalia/plugins/sc-display-manager/manifest.json".source =
              config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/manifest.json";
            xdg.configFile."noctalia/plugins/sc-display-manager/Main.qml".source =
              config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/Main.qml";
            xdg.configFile."noctalia/plugins/sc-display-manager/BarWidget.qml".source =
              config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/BarWidget.qml";

            systemd.user.services.noctalia-display-manager = {
              Unit = {
                Description = "Enable the Noctalia display-manager plugin (niri session)";
                PartOf = [ "noctalia-shell.service" ];
                After = [ "noctalia-shell.service" ];
                Requires = [ "noctalia-shell.service" ];
              };
              Install.WantedBy = [ "noctalia-shell.service" ];
              Service = {
                Type = "oneshot";
                RemainAfterExit = true;
                ExecStart = "${enablePlugin}/bin/noctalia-enable-display-manager";
              };
            };
          })
        ]
      );
    };
}
