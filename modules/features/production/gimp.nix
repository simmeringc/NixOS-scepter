# GIMP 3: raster image editor, the Photoshop analog (FOSS). For photo-style
# manipulation, compositing, and general image work; pixel art stays in Aseprite
# (gamedev/) and digital painting would be Krita if that need ever appears.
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
        home.packages = [ pkgs.gimp ];
      };
    };
}
