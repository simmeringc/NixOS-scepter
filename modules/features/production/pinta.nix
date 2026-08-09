# Pinta: simple raster editor, the Paint.NET analog (FOSS). The quick-edit slot:
# crop, annotate, resize, with layers and history but none of gimp.nix's weight.
# Heavy manipulation stays in gimp.nix, painting in krita.nix, pixel art in
# Aseprite (gamedev/).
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
        home.packages = [ pkgs.pinta ];
      };
    };
}
