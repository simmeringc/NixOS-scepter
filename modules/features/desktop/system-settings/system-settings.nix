# System Settings (subsystems/system-settings/): every settings and monitoring surface
# behind one window. The consolidation of the five standalone Quickshell apps: the domain
# CLIs (security-manager, disk-manager, nixos-manager, device-manager, wslayout) stay the
# brains in their own feature modules; this module owns the one face over them.
#
# Three pieces, one concern, foldered together:
#   - system-settings.sh + main.sh, the CLI (beside this file): the worst-of bar state
#     roll-up and the idempotent `gui` launcher. Installed SYSTEM-wide like the other
#     app CLIs, because the Noctalia bar (a systemd user service) resolves
#     /run/current-system/sw/bin.
#   - this module: the option and the packaging.
#   - app/, the Quickshell window: shared component library at the root, one
#     subdirectory per section.
{
  flake.modules.nixos.system-settings =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.desktop.systemSettings;

      systemSettings = pkgs.writeShellApplication {
        name = "system-settings";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
          pkgs.gawk
          pkgs.gnugrep
        ];
        # The domain CLIs, qs and niri resolve from the ambient PATH on purpose: each
        # belongs to its own feature (or the running session), and this CLI degrades
        # honestly without them - a silent domain reads as "off", never as healthy.
        # Composition order matters: sections + actions first, then main.sh
        # (usage + dispatch, which must come last).
        text = builtins.readFile ./system-settings.sh + builtins.readFile ./main.sh;
      };
    in
    {
      options.my.desktop.systemSettings = {
        enable = lib.mkEnableOption "System Settings (the one window over the domain CLIs)";
      };

      config = lib.mkIf cfg.enable {
        environment.systemPackages = [ systemSettings ];
      };
    };

  flake.modules.homeManager.system-settings =
    {
      osConfig,
      config,
      pkgs,
      lib,
      ...
    }:
    let
      # Standard `or false` polarity for the standalone HM path.
      enabled = (osConfig.my.desktop.systemSettings.enable or false) && osConfig.my.roles.graphical;
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      appSrc = "${config.home.homeDirectory}/nixos/modules/features/desktop/system-settings/app";
      pluginSrc = "${config.home.homeDirectory}/nixos/modules/features/desktop/system-settings/plugin";

      # Enable the gear plugin, and retire the seven per-app pills it replaced.
      # Placement is NOT done here: the gear is in noctalia-bar-order.nix's declared
      # tail, which creates the widget and pins it left of the cheatsheet. The retire
      # half mirrors the sc-airlock rename migration: nothing else in the repo removes
      # a plugin state or widget, so the deletions live with the thing that supersedes
      # them. Merge-only jq through a temp file, retried because Noctalia writes these
      # files on first run; idempotent, so it survives every login thereafter.
      enablePlugin = pkgs.writeShellApplication {
        name = "noctalia-enable-system-settings";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          plugins="$HOME/.config/noctalia/plugins.json"
          settings="$HOME/.config/noctalia/settings.json"

          # 1. Enable the gear; drop the seven retired plugin states in the same write.
          for _ in $(seq 1 30); do
            if [ -f "$plugins" ]; then
              if [ "$(jq -r '
                    (.states["sc-system-settings"].enabled // false)
                    and ([.states | keys[] | select(
                          . == "sc-security-manager" or . == "sc-disk-manager"
                          or . == "sc-nixos-manager" or . == "sc-wslayout"
                          or . == "sc-device-manager" or . == "sc-backup-status"
                          or . == "sc-colorpicker-status")] | length == 0)
                  ' "$plugins" 2>/dev/null)" != "true" ]; then
                tmp="$(mktemp "$plugins.XXXXXX")"
                if jq '
                      .states["sc-system-settings"] = ((.states["sc-system-settings"] // {}) + {enabled: true})
                      | del(.states["sc-security-manager"], .states["sc-disk-manager"],
                            .states["sc-nixos-manager"], .states["sc-wslayout"],
                            .states["sc-device-manager"], .states["sc-backup-status"],
                            .states["sc-colorpicker-status"])
                    ' "$plugins" > "$tmp" 2>/dev/null; then
                  mv "$tmp" "$plugins"
                else
                  rm -f "$tmp"
                fi
              fi
              break
            fi
            sleep 1
          done

          # 2. Strip the seven retired widgets from every bar cluster. The gear's own
          # widget is bar-order's business.
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if jq -e '
                    def retired: .id == "plugin:sc-security-manager" or .id == "plugin:sc-disk-manager"
                      or .id == "plugin:sc-nixos-manager" or .id == "plugin:sc-wslayout"
                      or .id == "plugin:sc-device-manager" or .id == "plugin:sc-backup-status"
                      or .id == "plugin:sc-colorpicker-status";
                    [.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                      | any(retired) | not
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    def retired: .id == "plugin:sc-security-manager" or .id == "plugin:sc-disk-manager"
                      or .id == "plugin:sc-nixos-manager" or .id == "plugin:sc-wslayout"
                      or .id == "plugin:sc-device-manager" or .id == "plugin:sc-backup-status"
                      or .id == "plugin:sc-colorpicker-status";
                    .bar.widgets.left   = ((.bar.widgets.left   // []) | map(select(retired | not)))
                    | .bar.widgets.center = ((.bar.widgets.center // []) | map(select(retired | not)))
                    | .bar.widgets.right  = ((.bar.widgets.right  // []) | map(select(retired | not)))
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
      # The raise path asks niri for the window, so the face ships on niri sessions only;
      # the CLI half above is desktop-neutral.
      config = lib.mkIf (enabled && onNiri) {
        # The window: a standalone Quickshell instance, launched by `system-settings gui`
        # or the desktop entry. Whole-dir out-of-store symlink: nothing writes into a
        # quickshell config dir, so per-file links buy nothing. QML edits go live on next
        # launch, no rebuild.
        home.packages = [ pkgs.quickshell ];
        xdg.configFile."quickshell/system-settings".source = config.lib.file.mkOutOfStoreSymlink appSrc;
        xdg.desktopEntries.system-settings = {
          name = "System Settings";
          genericName = "System settings";
          comment = "Security, storage, NixOS, devices and workspaces in one window";
          exec = "system-settings gui";
          terminal = false;
          categories = [
            "System"
            "Settings"
          ];
        };

        # The gear: per-FILE out-of-store symlinks (the plugin dir must stay writable
        # for Noctalia), edits live on shell restart.
        xdg.configFile."noctalia/plugins/sc-system-settings/manifest.json".source =
          config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/manifest.json";
        xdg.configFile."noctalia/plugins/sc-system-settings/Main.qml".source =
          config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/Main.qml";
        xdg.configFile."noctalia/plugins/sc-system-settings/BarWidget.qml".source =
          config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/BarWidget.qml";

        systemd.user.services.noctalia-system-settings = {
          Unit = {
            Description = "Enable the Noctalia System Settings gear, retire the app pills (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            After = [ "noctalia-shell.service" ];
            Requires = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${enablePlugin}/bin/noctalia-enable-system-settings";
          };
        };
      };
    };
}
