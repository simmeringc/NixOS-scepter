# VLC media player (user app). Player config stays user-managed; exactly one setting is
# baked into the package instead, because it is a tiling bug rather than a preference.
#
# VLC's Qt interface defaults to "Resize interface to the native video size"
# (qt-video-autoresize): the moment playback starts, VLC resizes its OWN window to the
# video's dimensions. niri honors that resize, so a window that opened as a correct
# full-height column collapses a second later. Measured 2026-08-22 off `niri msg
# event-stream`: the window opened at 1256x1384 (the normal 0.5-proportion column on DP-3),
# held it for the whole startup, then snapped to 1280x816 as the first frame decoded —
# 1920x1224 physical at scale 1.5, i.e. a 1080p frame plus VLC's control bar. A smaller
# file shrinks it further, which is why it reads as "VLC opened in a quarter tile" when it
# actually opened right and then shrank itself. --no-qt-video-autoresize removes the
# resize; verified the tile then holds 1256x1384 through playback.
#
# The other MIME handlers were measured the same way and are NOT affected: Loupe, Papers
# and Zed each opened at a full 1256x1384 column and stayed there. This is VLC's own
# option, not a niri layout default, so nothing here belongs in a window rule.
#
# A flag rather than a vlcrc line: VLC rewrites ~/.config/vlc/vlcrc whenever preferences
# are saved, so a Home Manager symlink there would be a read-only file the app needs to
# write — the same trap desktop/mime.nix documents for mimeapps.list. A flag on the binary
# cannot be lost that way.
#
# symlinkJoin rather than overrideAttrs: overriding the derivation rebuilds VLC from source
# for a one-word wrapper. The desktop entry's Exec and TryExec are absolute store paths to
# the unwrapped binary, so they are rewritten to the wrapper here; without that, every
# double-click would bypass it (desktop/mime.nix pins all of VLC's audio/* and video/*
# types to vlc.desktop). The aliases beside it (cvlc, qvlc, rvlc, svlc, nvlc) are left
# unwrapped: they are terminal/dummy-interface entry points, and the Qt interface this flag
# configures is not what they start.
#
# Gated on the graphical role (GUI app); reads it via osConfig. See profiles/profiles.nix.
{
  flake.modules.homeManager.vlc =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      vlc = pkgs.symlinkJoin {
        name = "vlc-${pkgs.vlc.version}-no-autoresize";
        paths = [ pkgs.vlc ];
        nativeBuildInputs = [ pkgs.makeWrapper ];
        postBuild = ''
          wrapProgram $out/bin/vlc --add-flags "--no-qt-video-autoresize"

          rm $out/share/applications/vlc.desktop
          substitute ${pkgs.vlc}/share/applications/vlc.desktop \
            $out/share/applications/vlc.desktop \
            --replace-fail "${pkgs.vlc}/bin/vlc" "$out/bin/vlc"
        '';
      };
    in
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ vlc ];
      };
    };
}
