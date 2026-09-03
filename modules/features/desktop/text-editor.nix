# GNOME Text Editor: the plain editor for everyday files, and the default handler for
# every text type mime.nix pins. Plain means exactly that: no completion, no model, no
# account, nothing that sends a buffer anywhere. It exists because the code editor (dev/
# zed.nix) is not that: with an account signed in, Zed's edit prediction is on by default
# and ships the text around the cursor to a server as you type, and on 2026-09-02 a file of
# freshly rotated credentials went through it. Zed now has AI switched off, but the plain
# editor is the one that opens a double-clicked file from here on.
#
# GTK4, like its siblings loupe, papers and gnome-calculator, so it scales correctly at 1.5.
# Package only; its settings are state the app rewrites. Gated on the graphical role; reads
# it via osConfig. See modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.text-editor =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ pkgs.gnome-text-editor ];
      };
    };
}
