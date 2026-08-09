# gdu: disk-usage analyzer in a TUI (ncdu-style tree, parallel scan so it is fast on
# big directories). The triage tool for "what is eating the disk" at a prompt or over
# SSH; filelight.nix beside this file is the graphical sunburst view of the same
# question. No programs.gdu HM module exists, so a bare package like bandwhich.
#
# Gated on the cli role; reads it via osConfig. See modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.gdu =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.cli {
        home.packages = [ pkgs.gdu ];
      };
    };
}
