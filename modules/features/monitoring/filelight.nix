# Filelight: interactive sunburst map of disk usage (the DaisyDisk of Linux). Click a
# ring segment to descend into that directory, delete from inside the app. Covers the
# axis btop's fill-level bars don't: not "how full is the disk" but "what is eating it".
# gdu.nix beside this file is the terminal answer to the same question.
#
# Qt app from kdePackages; runs fine under niri, and the KDE session is already
# selectable on this box so the dependency set is nothing new. No programs.filelight
# HM module exists, so a bare package like bandwhich.
#
# Gated on the graphical role like ram-alert; reads it via osConfig. See
# modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.filelight =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ pkgs.kdePackages.filelight ];
      };
    };
}
