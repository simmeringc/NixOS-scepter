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
      };
    };
}
