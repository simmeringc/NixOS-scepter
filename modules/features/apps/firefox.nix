# Firefox (user-level, via Home Manager). Moved off the system-level NixOS
# programs.firefox so the browser and its profile config live in the user environment
# alongside the other apps. Profiles/extensions/settings can be declared here later.
{
  flake.modules.homeManager.firefox = {
    programs.firefox.enable = true;
  };
}
