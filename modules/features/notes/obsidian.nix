# Obsidian notes app (user app), installed through the application door
# (security/confinement/): the community-plugin ecosystem is third-party code with the
# app's full authority, which is exactly what the door exists to bound. The box holds
# the vaults folder and the app's own config; the rest of $HOME does not exist inside.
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
        my.apps.obsidian = {
          package = pkgs.obsidian;
          # ~/obsidian is the vaults folder (all vaults, so a new vault needs no repo
          # edit); ~/.config/obsidian is Electron's user-data dir for the app itself.
          homeRw = [
            "obsidian"
            ".config/obsidian"
          ];
          gpu = true;
          # The helper CLI (Claude drives Obsidian with it) rides in the same box: it
          # finds the app through the socket in the box's per-app runtime dir, which
          # nothing outside the box can see. Left undeclared it sat on PATH raw and
          # could not find the boxed app at all.
          cli = [ "obsidian-cli" ];
          # Electron picks Wayland on its own when the hint is auto and only a Wayland
          # socket is visible; without it, some builds probe for X11 and give up.
          env.ELECTRON_OZONE_PLATFORM_HINT = "auto";
        };
      };
    };
}
