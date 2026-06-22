# High-performance power profile, always. Implements my.power.performance.enable.
#
# power-profiles-daemon (pulled in by GNOME and KDE) does not persist the selected
# profile across reboots; it starts at "balanced". So a oneshot service re-asserts
# "performance" on every boot, after the daemon is up. This is the desktop-neutral knob:
# both GNOME's and KDE's power-mode UI read the daemon, so they will show "Performance".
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
        systemd.services.power-profile-performance = {
          description = "Force power-profiles-daemon to the performance profile";
          # Needs the daemon and the system bus up before powerprofilesctl can talk to it.
          after = [ "power-profiles-daemon.service" ];
          wants = [ "power-profiles-daemon.service" ];
          wantedBy = [ "multi-user.target" ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${pkgs.power-profiles-daemon}/bin/powerprofilesctl set performance";
          };
        };
      };
    };
}
