# Bitwarden password manager (user app): desktop vault app + the `bw` CLI. Vault,
# login, and settings are app-managed; nothing secret touches Nix (README.md §6.3).
# Autofill and passkeys live in the browser extension (force-installed by chrome.nix),
# not here: the desktop app adds vault management outside the browser and the CLI adds
# scripted vault access. Installed as the current daily driver; keepassxc.nix remains
# the planned migration target, and this does not block it.
# Gated on the graphical role (GUI app); reads it via osConfig. See profiles/profiles.nix.
#
# The desktop app is Electron, which defaults to the X11 backend, and niri runs no
# XWayland (desktop/niri/niri.nix), so a bare launch dies with "Missing X server or
# $DISPLAY". Same fix as tradingview.nix: force the native Wayland backend (wayland is
# forced, not hinted, since --ozone-platform=auto still picked x11 when tested there).
# The wrap covers the launcher path too: the .desktop Exec resolves via PATH to this
# wrapped bin.
#
# The app does not start at login, and there is nothing here to make it. Bitwarden's own
# "start automatically on login" writes ~/.config/autostart/bitwarden.desktop itself and
# rewrites it whenever its store path changes, which trips the persistence watcher
# (security/persistence.nix) on the next rebuild. That file belongs to the app, so Nix
# cannot hold it: declaring it as a store symlink only loses to the next rewrite. Turned
# off in the app 2026-08-16 instead. Launch it from the menu.
#
# Turning it off retired a tray-ordering drop-in this file used to carry, worth recording
# because the next autostarting Electron app hits the same race. Electron creates its tray
# icon once, at startup, and registers it with whatever owns org.kde.StatusNotifierWatcher
# at that instant; if nobody owns the name yet the registration is lost, with no retry, for
# the life of the process. Autostart fires from graphical-session.target with nothing
# ordering it after the bar, so measured here the app was past tray creation a full second
# before Noctalia's QML claimed the name. Ordering After=noctalia-shell.service does not fix
# it either: that unit is Type=simple and counts as started at exec. The fix is an
# ExecStartPre that polls for the DBus NAME; see git history for the unit that did it.
{
  flake.modules.homeManager.bitwarden =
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
            name = "bitwarden-desktop-wayland";
            paths = [ pkgs.bitwarden-desktop ];
            nativeBuildInputs = [ pkgs.makeWrapper ];
            postBuild = ''
              wrapProgram $out/bin/bitwarden \
                --add-flags "--ozone-platform=wayland --enable-features=UseOzonePlatform"
            '';
          })
          pkgs.bitwarden-cli
        ];
      };
    };

  # Cross-layer companion (README.md §5.3): bitwarden-desktop pins an Electron that
  # nixpkgs has marked insecure (EOL upstream), so evaluation fails without an explicit
  # permit. Deliberate trade-off, accepted: the vault is end-to-end encrypted and the app
  # renders no arbitrary web content, and nixpkgs itself ships the package against this
  # Electron. The permit is exact-version on purpose: when nixpkgs bumps to another EOL
  # Electron the build fails loudly again and the permit gets re-reviewed, and a future
  # `nix flake update` that reaches a current Electron makes it inert. The standalone
  # homeConfigurations path needs the same permit in hosts/home.nix (its own pkgs import).
  flake.modules.nixos.bitwarden =
    { config, lib, ... }:
    {
      config = lib.mkIf config.my.roles.graphical {
        nixpkgs.config.permittedInsecurePackages = [ "electron-39.8.10" ];
      };
    };
}
