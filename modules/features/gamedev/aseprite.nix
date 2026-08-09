# Aseprite: pixel-art and sprite-animation editor, the de-facto standard for the
# craft. Unfree license, permitted by allowUnfree in base/nix.nix (and home.nix on
# the standalone path). The license is source-available and permits self-compiled
# use, which is exactly what nixpkgs does: it builds from source, so this is the
# legitimate free path to Aseprite.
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
        home.packages = [ pkgs.aseprite ];
      };
    };
}
