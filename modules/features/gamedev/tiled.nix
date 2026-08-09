# Tiled: standalone tile-map editor (FOSS). For hand-authored maps (hub towns,
# overworlds); procedurally generated levels live in game code and never touch it,
# so this is the least-load-bearing of the toolchain. Godot imports its formats.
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
        home.packages = [ pkgs.tiled ];
      };
    };
}
