# herdr: a terminal multiplexer built around coding agents (user app). Panes are real
# PTYs held by a background server, so sessions outlive the terminal window and an ssh
# drop, and the sidebar reports each agent as working, blocked, done or idle.
#
# Package-only, deliberately: there is no programs.* module for it, and its config file is
# app-managed (herdr rewrites it from its own settings UI). Declare settings here only if
# something needs to survive a reinstall.
#
# The package comes from upstream's flake input rather than an overlay. `pkgs.herdr` would
# not exist on the standalone Home Manager door (hosts/home.nix), which builds its own
# pkgs with no overlays applied; closing over `inputs` works on both doors.
#
# Gated on the cli role (a terminal tool, wanted on any interactive host); reads it via
# osConfig. See profiles/profiles.nix.
{ inputs, ... }:
{
  flake.modules.homeManager.herdr =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.cli {
        home.packages = [ inputs.herdr.packages.${pkgs.stdenv.hostPlatform.system}.default ];
      };
    };
}
