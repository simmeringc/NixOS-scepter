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
{
  flake.modules.homeManager.bitwarden =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      # Electron creates its tray icon once, at startup, and registers it with whatever
      # owns org.kde.StatusNotifierWatcher at that instant. If nothing owns the name yet
      # the registration is simply lost: there is no retry, and the icon never appears
      # for the life of the process.
      #
      # That is a race Bitwarden loses at every login. Measured on this machine:
      #   15:35:14.607  Starting Bitwarden
      #   15:35:14.620  Started Noctalia desktop shell   (exec, not ready)
      #   15:35:15.8    Noctalia QML actually up, watcher name finally owned
      # Autostart fires from graphical-session.target with nothing ordering it after the
      # shell, so the app is up and past tray creation a full second before there is a
      # tray to register with. Enabling "tray icon" in Bitwarden changes nothing, which
      # is what makes this look like a broken setting rather than a timing bug.
      #
      # Ordering after noctalia-shell.service is not sufficient on its own: it is
      # Type=simple, so systemd calls it started the moment it execs, well before QML
      # has claimed the DBus name. So wait for the NAME, which is the thing that
      # actually has to exist.
      #
      # Deliberately DE-agnostic and non-blocking: GNOME and KDE own the same name from
      # their own shells, and if no watcher ever appears this gives up after ~15s and
      # lets the app start anyway. A password manager must never fail to launch because
      # a bar did not.
      waitForTray = pkgs.writeShellApplication {
        name = "wait-for-status-notifier-watcher";
        runtimeInputs = [
          pkgs.systemd # busctl
          pkgs.coreutils
        ];
        text = ''
          for _ in $(seq 1 60); do
            if busctl --user status org.kde.StatusNotifierWatcher >/dev/null 2>&1; then
              exit 0
            fi
            sleep 0.25
          done
          exit 0
        '';
      };
    in
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        # Drop-in over the unit the XDG autostart generator builds from Bitwarden's
        # .desktop file. A drop-in rather than a hand-written unit so the app keeps
        # being launched the way its own desktop entry says, and this only adds the
        # ordering it was missing.
        xdg.configFile."systemd/user/app-bitwarden@autostart.service.d/wait-for-tray.conf".text = ''
          [Unit]
          # Ordering only. A desktop without this unit skips the line rather than failing.
          After=noctalia-shell.service

          [Service]
          ExecStartPre=${waitForTray}/bin/wait-for-status-notifier-watcher
        '';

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
