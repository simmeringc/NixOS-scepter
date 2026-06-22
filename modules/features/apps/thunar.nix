# Thunar (XFCE): the GUI file manager for graphical hosts, providing the mouse drag-and-drop
# the terminal yazi (dev/shell/yazi.nix) cannot. niri pulls in no desktop environment and
# GNOME's Nautilus left with it, so this is the standalone graphical file manager; yazi stays
# for keyboard-driven work.
#
# Uses the programs.thunar NixOS module (prefer-a-module over a bare package, README.md §6.3):
# a file manager is only useful with its supporting daemons, which a lone `pkgs.thunar` would
# miss. They are genuinely system services (README.md §6 allows nixos-class for must-be-system
# bits), so this feature is nixos class, not Home Manager:
#   tumbler   thumbnails (images, etc.) in the file view
#   gvfs      trash, removable-media mounts, and MTP/network locations
#   volman    auto-handling of plugged-in volumes (thunar-volman plugin)
#   archive   create/extract archives from the context menu (thunar-archive-plugin)
# Thunar is a GTK app, so it runs natively on Wayland (works with XWayland off, README §2).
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

        # Supporting daemons. gvfs powers trash and mounting; tumbler renders thumbnails.
        services.gvfs.enable = true;
        services.tumbler.enable = true;
      };
    };
}
