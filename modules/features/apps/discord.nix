# Discord chat client (user app). Package only; account and settings are app-managed.
# Unfree license, permitted globally by nixpkgs.config.allowUnfree in base/nix.nix.
{
  flake.modules.homeManager.discord =
    { pkgs, ... }:
    {
      home.packages = [ pkgs.discord ];
    };
}
