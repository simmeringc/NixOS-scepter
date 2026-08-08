# wev: Wayland key-event viewer, the Karabiner-EventViewer equivalent. Run it in a
# terminal (`wev -f wl_keyboard:key` for key events only), focus its small window, and
# every press/release streams to the terminal with its keysym. It shows what apps
# receive, so the output is post-xremap (Super+C reads as Ctrl+C), which is exactly what
# makes it useful for verifying the macKeys remaps (desktop/mac-keys.nix).
# Gated on the graphical role (GUI tool); reads it via osConfig. See profiles/profiles.nix.
{
  flake.modules.homeManager.wev =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ pkgs.wev ];
      };
    };
}
