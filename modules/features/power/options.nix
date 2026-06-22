# Power-policy options: desktop-neutral knobs a host flips. The implementations live
# beside this file (performance.nix, idle.nix) and in the per-desktop session modules
# (desktop/gnome/gnome-dconf.nix, desktop/kde/plasma-config.nix), all gating on these. Declared
# here (not in a specific impl) so the namespace is one place, mirroring desktop/options.nix.
{
  flake.modules.nixos.power =
    { lib, ... }:
    {
      options.my.power = {
        performance.enable = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Force the system to run in the high-performance power profile at all times
            (power-profiles-daemon set to "performance" on every boot). Desktop-neutral:
            GNOME's and KDE's "Performance" power mode both reflect this same daemon state.
          '';
        };

        preventIdle.enable = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Never auto-suspend, blank the screen, or lock from inactivity. Spans layers:
            a logind backstop (idle.nix) plus the active desktop's session settings
            (GNOME dconf in desktop/gnome/gnome-dconf.nix, KDE powerdevil/kscreenlocker in
            desktop/kde/plasma-config.nix). Manual suspend/lock stay available; only the
            inactivity-triggered actions are disabled.
          '';
        };
      };
    };
}
