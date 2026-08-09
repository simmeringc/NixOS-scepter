# Media production toolchain toggle, declared once here (the gamedev/options.nix
# pattern) so each tool stays its own single-concern file (README.md §6.2). A host
# toggle, not role-derived: not every graphical workstation edits media. Tool files
# are homeManager class and read this via osConfig with an `or false` default
# (README.md §5.4).
{
  flake.modules.nixos.production =
    { lib, ... }:
    {
      options.my.production.enable = lib.mkEnableOption "the media production toolchain (modules/features/production/)";
    };
}
