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
#
# The same missing wrapper costs the app its desktop notifications, which is why price
# alerts fired silently. Electron has no D-Bus notification code of its own: it dlopens
# libnotify.so.4 (then .so.1) the first time a notification is raised, and returns a null
# presenter if neither resolves, dropping every notification with no error anywhere. The
# snap bundles no libnotify, nixpkgs adds none to the wrapper's LD_LIBRARY_PATH, and NixOS
# has no ldconfig cache to fall back on, so the dlopen could never succeed -- verified by
# replaying it under the running process's exact environment. The app's own
# alertSettings.enableShowNotification was true the whole time, and its alert sound is web
# audio on a separate path, so the alert was audible while the card never appeared.
# Firefox got this right (its nixpkgs wrapper carries libnotify) and was the comparison
# that isolated the fault to this wrapper. Firefox itself was removed on 2026-08-23, and
# the web app's half of the alert path went with it: the pre-seeded notification consent
# for https://www.tradingview.com lived in browsers/firefox.nix and has no Chrome
# equivalent declared yet. The desktop app, which is what this file is about, is a
# separate delivery path and is unaffected. See
# subsystems/browsers/2026-08-23_chrome-only.md.
{
  flake.modules.homeManager.trading =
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
                --add-flags "--ozone-platform=wayland --enable-features=UseOzonePlatform" \
                --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath [ pkgs.libnotify ]}"
            '';
          })
        ];
      };
    };
}
