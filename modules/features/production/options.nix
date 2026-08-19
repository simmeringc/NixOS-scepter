# Media production toolchain toggle, declared once here (the gamedev/options.nix
# pattern) so each tool stays its own single-concern file. A host
# toggle, not role-derived: not every graphical workstation edits media. Tool files
# are homeManager class and read this via osConfig with an `or false` default
# (the standalone stub osConfig defines only my.roles).
{
  flake.modules.nixos.production =
    { lib, ... }:
    {
      options.my.production.enable = lib.mkEnableOption "the media production toolchain (modules/features/production/)";
    };
}
