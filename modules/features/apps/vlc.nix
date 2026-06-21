# VLC media player (user app). Package only; player config stays user-managed.
{
  flake.modules.homeManager.vlc =
    { pkgs, ... }:
    {
      home.packages = [ pkgs.vlc ];
    };
}
