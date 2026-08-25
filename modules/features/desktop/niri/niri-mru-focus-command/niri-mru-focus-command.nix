# Let niri's recent-windows switcher REPORT its choice instead of acting on it
# (patches niri).
#
# The problem this exists for is structural, not a bug in niri. On this machine a
# "workspace" is a set of lanes, and every workspace but the active one is parked on an
# invisible output (niri-desktops/). Only the shell knows that, so only the shell can
# reach a window on another workspace: bring its lanes over first, then focus. niri's
# own most-recently-used switcher (Mod+Tab) lists every window including the parked ones
# and commits with a plain compositor focus, which lands the keyboard on a display nobody
# can see -- the chord reads as doing nothing at all across workspaces.
#
# The patch adds one config node, `recent-windows { focus-command ... }`. When it is set,
# confirming the switcher runs that command with the chosen window's id appended and
# focuses NOTHING itself. config.kdl points it at the plugin's `focusWindow` verb, which
# is the same path Alt+Tab has always used and the reason Alt+Tab never had this problem.
#
# REPORTING, not doing, is the whole point. niri focusing the window as well and letting
# the shell "fix it up" afterwards is what the previous attempt did from the plugin side,
# inferring intent from the focus event: it raced the focus watchdog, and a second jump
# arriving mid-switch could not be told apart from the scaffolding focus of the first.
# An explicit id carries the intent that a focus event cannot. See
# subsystems/window-management/2026-08-22_quick-switcher-rebuild.md.
#
# Empty focus-command (the default, and stock niri) focuses in the compositor exactly as
# before, so dropping this patch degrades to upstream behaviour rather than breaking:
# Mod+Tab keeps working within a workspace and stops crossing them.
#
# Same packaging as niri-ipc-geometry/ and srgb-clamp/: the overlay appends to niri's
# patch list, so they compose. On a niri bump, rebase this alongside the others -- it
# touches `RecentWindows`/`RecentWindowsPart` in niri-config and `close_mru`/`confirm_mru`
# in src/niri.rs, and `close_mru`'s return type changes, so a bump that moves any of those
# fails the build loudly rather than silently dropping the feature.
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      config = lib.mkIf (config.my.desktop.environment == "niri") {
        nixpkgs.overlays = [
          (_final: prev: {
            niri = prev.niri.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./mru-focus-command.patch ];
            });
          })
        ];
      };
    };
}
