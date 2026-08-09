# Calibre: e-book library manager (conversion, editing, USB e-reader sync, and the
# content server for reading on other devices). Linux is a first-class platform for it.
# vlc.nix beside this file owns video; this owns books.
#
# Via the programs.calibre HM module (README.md §6.3); its plugins option stays unset
# until a plugin is actually wanted.
#
# Gated on the graphical role like vlc; reads it via osConfig. See
# modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.calibre =
    { osConfig, lib, ... }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        programs.calibre.enable = true;
      };
    };
}
