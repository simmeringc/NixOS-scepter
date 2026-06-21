# Obsidian notes app (user app). Package only; vault config stays user-managed.
{
  flake.modules.homeManager.obsidian =
    { pkgs, ... }:
    {
      home.packages = [ pkgs.obsidian ];
    };
}
