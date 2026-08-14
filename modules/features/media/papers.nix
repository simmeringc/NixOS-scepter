# Papers: GNOME's document viewer (the Evince successor, GTK4 and Rust). The PDF slot, and
# with it djvu, comic books, and Illustrator files. Third of the plain viewers beside
# loupe.nix (images) and vlc.nix (playback); calibre.nix beside them owns e-books, which is
# a library manager's job rather than a viewer's.
#
# Every claimant for application/pdf here is an editor or a browser (Calibre, Chrome,
# LibreOffice Draw, GIMP, Krita, Inkscape), and "calibre-ebook-viewer" sorts first, so a
# double-clicked PDF opened Calibre's e-book viewer. desktop/mime.nix pins the default.
#
# Package only; there is no programs.papers HM module. Gated on the graphical role like
# vlc; reads it via osConfig. See modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.papers =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ pkgs.papers ];
      };
    };
}
