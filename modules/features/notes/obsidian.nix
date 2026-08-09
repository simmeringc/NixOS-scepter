# Obsidian notes app (user app). Package only; vault config stays user-managed.
# Gated on the graphical role (GUI app); reads it via osConfig. See profiles/profiles.nix.
{
  flake.modules.homeManager.obsidian =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ pkgs.obsidian ];
      };
    };
}
