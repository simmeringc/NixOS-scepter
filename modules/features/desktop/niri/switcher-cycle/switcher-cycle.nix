# Noctalia launcher patch, two halves with different fates (2026-08-22):
#
# 1. LauncherCore cycleSession release-commit - DEAD CODE since the hold-to-cycle
#    chords retired for the quick switcher (niri-desktops/plugin/Main.qml,
#    quickSwitch; subsystems/window-management/2026-08-22_quick-switcher-rebuild.md).
#    Nothing sets cycleSession any more; the machinery is inert inside the build.
# 2. Folds the stock WindowsProvider's ">win" command under
#    appLauncher.enableWindowsSearch, so with that flag off the plugin's park-aware
#    provider owns ">win" (the stock list leaks hidden-workspace windows and focusing
#    them lands on the invisible parking output). STILL LOAD-BEARING for the static
#    window menus (Mod+Alt+Space / Mod+Ctrl+Space).
#
# The patch stays for half 2; trim half 1 out of the .patch at the next noctalia
# bump that forces a rebase anyway (editing the patch alone forces a noctalia
# rebuild for zero behavior change).
#
# Overlay-with-patch, same shape as noctalia-lane-rename.nix. Written against
# noctalia-shell 4.7.7; a bump that breaks it fails the build loudly. Rollback:
# drop the host flip and rebuild for stock noctalia-shell. Both this file and the
# .patch must be git-added or the flake cannot see them.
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
