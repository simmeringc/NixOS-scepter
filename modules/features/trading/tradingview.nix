# TradingView charting desktop app (user app). Account and settings are app-managed.
# Unfree license, permitted globally by nixpkgs.config.allowUnfree in base/nix.nix.
# Gated on my.trading.enable (declared in options.nix here), a host toggle like
# gamedev/: trading tools are opt-in per machine, not implied by the graphical role.
#
# The nixpkgs package repackages the upstream snap: a raw Electron binary with no ozone
# handling in its wrapper. Electron defaults to the X11 backend, which a bare launch under
# niri historically had no server for ("Missing X server or $DISPLAY"; xwayland-satellite
# now covers X11 apps, desktop/niri/niri-xwayland.nix, but native Wayland still renders
# crisper than XWayland, so the wrap stays).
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
      config = lib.mkIf (osConfig.my.trading.enable or false) {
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
