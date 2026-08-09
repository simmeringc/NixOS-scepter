# Game development toolchain toggle, declared once here (the desktop/options.nix
# pattern) so each tool in this folder can stay its own single-concern file
# (README.md §6.2: the tools are independent, so one file each, no bucket).
#
# A host toggle, not role-derived, for the same reason as gaming/steam.nix: not
# every graphical workstation makes games. The tool files are homeManager class
# and read this via osConfig with an `or false` default (README.md §5.4).
{
  flake.modules.nixos.gamedev =
    { lib, ... }:
    {
      options.my.gamedev.enable = lib.mkEnableOption "the game development toolchain (modules/features/gamedev/)";
    };
}
