# The user folders (the XDG "user dirs"), declared, and created at every activation so a
# fresh install has them before anything writes there. The one that matters: Downloads IS
# ~/inbox. Five things already save into that folder (niri screenshots and recordings,
# Kooha, Brave's downloads, yt-dlp) and nothing created it; it existed only because
# something had once written to it. Declaring it as the download directory also makes
# every app that honours XDG_DOWNLOAD_DIR (file choosers, Thunderbird, Kooha) land in the
# same place, which is the point of an inbox: one folder for everything still to be sorted.
#
# Music, Templates and Public are set to null so they are neither created nor advertised;
# nothing here uses them. Desktop, Documents, Pictures and Videos keep their standard names
# because apps and portals expect them to exist. Gated on the graphical role; reads it via
# osConfig. See modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.user-dirs =
    {
      osConfig,
      config,
      lib,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        xdg.userDirs = {
          enable = true;
          createDirectories = true;
          download = "${config.home.homeDirectory}/inbox";
          music = null;
          templates = null;
          publicShare = null;
        };
      };
    };
}
