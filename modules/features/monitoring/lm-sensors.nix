# lm_sensors: the `sensors` command for hardware temperatures, fan speeds, and voltages.
# Also the temperature backend btop reads (monitoring/btop.nix), so it earns its place even
# when you never run `sensors` by hand.
#
# Gated on the cli role; reads it via osConfig. See modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.lm-sensors =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.cli {
        home.packages = [ pkgs.lm_sensors ];
      };
    };
}
