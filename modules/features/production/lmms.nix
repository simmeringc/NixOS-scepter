# LMMS: FL Studio-style DAW (FOSS), the general-purpose music composer. Sits beside
# furnace.nix deliberately: LMMS covers modern/orchestral-leaning composition,
# Furnace covers authentic chiptune; different crafts, so two files (README.md §6.2).
# Audio *editing* (trim/normalize/layer) is audacity.nix, not a DAW's job here.
{
  flake.modules.homeManager.production =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf (osConfig.my.production.enable or false) {
        home.packages = [ pkgs.lmms ];
      };
    };
}
