# Firefox (user-level, via Home Manager). Moved off the system-level NixOS
# programs.firefox so the browser and its profile config live in the user environment
# alongside the other apps. Profiles/extensions/settings can be declared here later.
# Gated on the graphical role (GUI app); reads it via osConfig. See profiles/profiles.nix.
{
  flake.modules.homeManager.firefox =
    { osConfig, lib, ... }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        programs.firefox.enable = true;
      };
    };
}
