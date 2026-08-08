# TradingView charting desktop app (user app). Account and settings are app-managed.
# Unfree license, permitted globally by nixpkgs.config.allowUnfree in base/nix.nix.
# Gated on the graphical role (GUI app); reads it via osConfig. See profiles/profiles.nix.
#
# The nixpkgs package repackages the upstream snap: a raw Electron binary with no ozone
# handling in its wrapper. Electron defaults to the X11 backend, and niri runs no XWayland
# (desktop/niri/niri.nix), so a bare launch dies with "Missing X server or $DISPLAY".
# The fix: force the native Wayland backend (--ozone-platform=auto still picked x11 when
# tested with another Electron app, so wayland is forced, not hinted). The wrap covers the
# launcher path too: the package's .desktop Exec is a bare "tradingview %U", resolved via
# PATH to this wrapped bin.
{
  flake.modules.homeManager.tradingview =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [
          (pkgs.symlinkJoin {
            name = "tradingview-wayland";
            paths = [ pkgs.tradingview ];
            nativeBuildInputs = [ pkgs.makeWrapper ];
            postBuild = ''
              wrapProgram $out/bin/tradingview \
                --add-flags "--ozone-platform=wayland --enable-features=UseOzonePlatform"
            '';
          })
        ];
      };
    };
}
