# Thunar (XFCE): the GUI file manager for graphical hosts. niri pulls in no desktop
# environment and GNOME's Nautilus left with it, so this is the standalone file manager
# (the terminal yazi that used to cover keyboard-driven file work was removed in the
# August 2026 simplification pass).
#
# Uses the programs.thunar NixOS module (prefer-a-module over a bare package, README.md §6.3):
# a file manager is only useful with its supporting daemons, which a lone `pkgs.thunar` would
# miss. They are genuinely system services (README.md §6 allows nixos-class for must-be-system
# bits), so this feature is nixos class, not Home Manager:
#   tumbler   thumbnails (images, etc.) in the file view
#   gvfs      trash, removable-media mounts, and MTP/network locations
#   volman    auto-handling of plugged-in volumes (thunar-volman plugin)
#   archive   create/extract archives from the context menu (thunar-archive-plugin)
#
# thunar-archive-plugin is a front end only: it shells out to whichever archive manager it
# finds, via the wrapper scripts in its libexec/thunar-archive-plugin/ (file-roller,
# engrampa, ark). With none of them installed the plugin loads and its menu entries never
# appear, so file-roller is installed here as the backend that makes it real. It doubles as
# the handler for a double-clicked .zip, which nothing else on the machine claimed. It is
# a system package rather than a user one because the plugin runs inside system-installed
# Thunar and resolves `file-roller` from PATH. Note xarchiver, the XFCE-native manager, has
# no wrapper script in this version and would not work.
# Thunar is a GTK app, so it runs natively on Wayland (no XWayland involved).
#
# Gated on the graphical role; reads it via config.my.roles (NixOS class, like pipewire.nix).
# See modules/features/profiles/profiles.nix.
{
  flake.modules.nixos.thunar =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf config.my.roles.graphical {
        programs.thunar = {
          enable = true;
          plugins = with pkgs.xfce; [
            thunar-volman
            thunar-archive-plugin
          ];
        };

        # The archive plugin's backend. Without it the plugin is inert; see the header.
        environment.systemPackages = [ pkgs.file-roller ];

        # Supporting daemons. gvfs powers trash and mounting; tumbler renders thumbnails.
        services.gvfs.enable = true;
        services.tumbler.enable = true;
      };
    };
}
