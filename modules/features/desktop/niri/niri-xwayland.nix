# X11 app support for niri: xwayland-satellite. niri runs no XWayland server of its
# own, but since 25.05 it spawns xwayland-satellite on demand (first X11 client) and
# sets DISPLAY for spawned apps, as long as the binary is on PATH. Installing it here
# is the whole integration; config.kdl needs nothing (the default xwayland-satellite
# section is enabled and resolves the binary from PATH).
#
# Added for Steam (gaming/steam.nix), whose client is X11-only. Wayland-native apps
# never touch this path; Electron apps we wrap to force Wayland (trading/tradingview.nix)
# stay wrapped because native Wayland still beats XWayland on crispness.
{
  flake.modules.nixos.desktop =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf (config.my.desktop.environment == "niri") {
        environment.systemPackages = [ pkgs.xwayland-satellite ];
      };
    };
}
