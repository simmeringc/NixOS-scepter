# High-performance power profile, always. Implements my.power.performance.enable.
#
# We enable power-profiles-daemon ourselves rather than relying on the desktop to pull it
# in: GNOME and KDE both enable it, but a bare compositor like niri does not, and without
# the daemon the oneshot below fails at boot. Owning the dependency keeps this knob truly
# desktop-neutral. ppd does not persist the selected profile across reboots (it starts at
# "balanced"), so a oneshot service re-asserts "performance" on every boot, after the
# daemon is up. GNOME's and KDE's power-mode UI read the same daemon, so they show
# "Performance" too.
#
# We force the profile rather than set powerManagement.cpuFreqGovernor, because when ppd
# is running it owns the CPU governor and would override a statically-set one. Working
# with ppd keeps the desktop power UI consistent with reality.
{
  flake.modules.nixos.power =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf config.my.power.performance.enable {
        # Own the daemon (see header): GNOME/KDE enable it, niri does not.
        services.power-profiles-daemon.enable = true;

        systemd.services.power-profile-performance = {
          description = "Force power-profiles-daemon to the performance profile";
          # Needs the daemon and the system bus up before powerprofilesctl can talk to it.
          after = [ "power-profiles-daemon.service" ];
          wants = [ "power-profiles-daemon.service" ];
          # Hook graphical.target, NOT multi-user.target: the daemon's own unit is ordered
          # After=multi-user.target, so a multi-user hook creates an ordering cycle
          # (multi-user waits for this oneshot, this oneshot waits for the daemon, the
          # daemon waits for multi-user) and systemd breaks it by dropping a job at boot.
          wantedBy = [ "graphical.target" ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${pkgs.power-profiles-daemon}/bin/powerprofilesctl set performance";
          };
        };
      };
    };
}
