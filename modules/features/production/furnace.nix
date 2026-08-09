# Furnace: multi-system chiptune tracker (FOSS). The authentic-retro music tool,
# emulating real sound chips; the natural fit for a pixel-art game's soundtrack.
# General-purpose composition lives in lmms.nix (see its header for the split).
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
        home.packages = [ pkgs.furnace ];
      };
    };
}
