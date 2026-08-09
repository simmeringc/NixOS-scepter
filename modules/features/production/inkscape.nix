# Inkscape: vector graphics editor (FOSS). For logos, wordmarks, UI mockups, and
# trailer text cards: anything that must scale cleanly or export at many sizes,
# which raster tools (gimp.nix, krita.nix) cannot do without redrawing.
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
        home.packages = [ pkgs.inkscape ];
      };
    };
}
