# bandwhich: per-process network bandwidth in a TUI (which process is using the network,
# and to where). The network-focused companion to btop's whole-system view.
#
# Gated on the cli role; reads it via osConfig. See modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.bandwhich =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.cli {
        home.packages = [ pkgs.bandwhich ];
      };
    };
}
