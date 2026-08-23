# Power-policy options: desktop-neutral knobs a host flips. The implementations live
# beside this file (performance.nix, devices.nix, idle.nix) and in the per-desktop session
# modules (desktop/gnome/gnome-dconf.nix, desktop/kde/plasma-config.nix,
# desktop/niri/noctalia-idle.nix), all gating on these. Declared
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
            Never auto-suspend or blank the screen from inactivity. Spans layers:
            a logind backstop (idle.nix) plus the active desktop's session settings
            (GNOME dconf in desktop/gnome/gnome-dconf.nix, KDE powerdevil in
            desktop/kde/plasma-config.nix, Noctalia's IdleService in
            desktop/niri/noctalia-idle.nix). Manual suspend stays available; only the
            inactivity-triggered actions are disabled. Auto-lock is a separate dial
            (autoLock.minutes) so the screen can lock without the machine sleeping.
          '';
        };

        autoLock.minutes = lib.mkOption {
          type = lib.types.ints.unsigned;
          default = 0;
          description = ''
            Lock the session after this many minutes of inactivity; 0 never locks.
            Deliberately independent of preventIdle: a workstation that must stay awake
            still wants its screen locked when nobody is at it.

            Implemented for niri (desktop/niri/noctalia-idle.nix). GNOME and KDE ignore
            it and keep following preventIdle, because GNOME couples its lock to screen
            blanking and neither session is what this host runs.
          '';
        };
      };
    };
}
