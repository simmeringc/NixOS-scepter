# Office suite toggle, declared once here (the production/options.nix pattern) so
# each tool stays its own single-concern file. A host toggle, not
# role-derived: not every graphical workstation writes documents. Tool files are
# homeManager class and read this via osConfig with an `or false` default
# (the standalone stub osConfig defines only my.roles).
{
  flake.modules.nixos.office =
    { lib, ... }:
    {
      options.my.office.enable = lib.mkEnableOption "the office suite (modules/features/office/)";
    };
}
