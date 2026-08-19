# Hold-to-cycle window switcher: patches noctalia-shell's LauncherCore so the
# niri-desktops plugin can run macOS Cmd+Tab sessions on the launcher - a second
# Alt+Tab with the chord still held steps the selection (Alt+Shift+Tab steps back),
# and releasing Alt activates the selection with no Enter. Also folds the stock
# WindowsProvider's ">win" command under appLauncher.enableWindowsSearch, so with
# that flag off the plugin's park-aware provider owns ">win" (the stock list leaks
# hidden-desktop windows and focusing them lands on the invisible parking output).
# The driving logic lives in niri-desktops/plugin/Main.qml (switcherChord) and its
# DesktopWindowsProvider; the binds live in config.kdl (Alt+Tab, Alt+Shift+Tab,
# Hyper+Tab).
#
# Overlay-with-patch, same shape as noctalia-lane-rename.nix. Written against
# noctalia-shell 4.7.7; a bump that breaks it fails the build loudly. Rollback:
# drop the host flip and rebuild for stock noctalia-shell. Both this file and the
# .patch must be git-added or the flake cannot see them (README.md §10).
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      options.my.desktop.niri.switcherCycle.enable =
        lib.mkEnableOption "hold-to-cycle window switcher sessions (patches noctalia-shell's launcher)";

      config = lib.mkIf config.my.desktop.niri.switcherCycle.enable {
        nixpkgs.overlays = [
          (_final: prev: {
            noctalia-shell = prev.noctalia-shell.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./launcher-cycle-session.patch ];
            });
          })
        ];
      };
    };
}
