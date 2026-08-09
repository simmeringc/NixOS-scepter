# Claude Desktop (official Linux beta, June 2026): Chat, Cowork, and Code in one app.
# Lives beside claude-code.nix: the CLI stays the daily driver; this adds the GUI.
# The package is built from Anthropic's official .deb in _claude-desktop-package.nix
# (underscore so import-tree skips it: it is a callPackage function, not a module).
# (see there for version bumps and the Cowork/qemu note). Login credentials persist
# via libsecret through gnome-keyring, which programs.niri already wires.
# Beta gaps vs macOS/Windows as of 2026-08: no Computer Use, no voice dictation.
#
# Gated on the graphical role; reads it via osConfig. See
# modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.claude-desktop =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ (pkgs.callPackage ./_claude-desktop-package.nix { }) ];
      };
    };
}
