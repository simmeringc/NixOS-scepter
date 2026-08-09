# Blender: the FOSS 3D suite. In the gamedev toolchain for the pre-rendered sprite
# workflow (model a character once, render it to sprite sheets from fixed angles,
# the classic way top-down games get large animation sets without hand-drawing
# every frame) and for any future real-3D work. A purely hand-drawn 2D game never
# opens it; kept installed because it is FOSS, binary-cached, and cheap to carry.
{
  flake.modules.homeManager.gamedev =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf (osConfig.my.gamedev.enable or false) {
        home.packages = [ pkgs.blender ];
      };
    };
}
