# Dolphin: KDE file manager, installed as a try-out beside Thunar.
# Folder tags and tag search are the reason (Thunar has neither). Thunar stays
# the inode/directory handler and Mod+E bind; this is just a package so it can
# be launched by name. Baloo is not enabled yet: tag assignment still works,
# tag search will not until the indexer is added and pointed at a tree.
#
# Qt app from kdePackages; same shape as filelight.nix (runs under niri, no
# programs.dolphin HM module, so a bare package). Gated on the graphical role.
{
  flake.modules.homeManager.dolphin =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ pkgs.kdePackages.dolphin ];
      };
    };
}
