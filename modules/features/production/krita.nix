# Krita: digital painting (FOSS, best in class for the craft). Fills the painted-art
# slot the rest of the image set does not: concept sketches, promo and key art, Steam
# capsule images. Pixel art stays in Aseprite (gamedev/), photo manipulation in
# gimp.nix; three raster tools, three different crafts.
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
        home.packages = [ pkgs.krita ];
      };
    };
}
