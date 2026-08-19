# Trading toolchain toggle, declared once here (the gamedev/options.nix pattern) so
# each trading tool can stay its own single-concern file as the set grows.
# A host toggle, not role-derived: not every graphical
# workstation trades. Tool files are homeManager class and read this via osConfig
# with an `or false` default.
{
  flake.modules.nixos.trading =
    { lib, ... }:
    {
      options.my.trading.enable = lib.mkEnableOption "the trading toolchain (modules/features/trading/)";
    };
}
