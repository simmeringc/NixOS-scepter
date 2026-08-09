# Discord chat client (user app). Package only; account and settings are app-managed.
# Unfree license, permitted globally by nixpkgs.config.allowUnfree in base/nix.nix.
# Gated on the graphical role (GUI app); reads it via osConfig. See profiles/profiles.nix.
{
  flake.modules.homeManager.discord =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ pkgs.discord ];
      };
    };
}
