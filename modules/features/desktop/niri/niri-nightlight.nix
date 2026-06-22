# niri color-temperature (f.lux equivalent), held at a constant 3100K all day.
#
# This is the niri counterpart of the GNOME Night Light in desktop/gnome/gnome-dconf.nix:
# the same 3100K, but driven differently because niri is a wlroots-style compositor, not
# Mutter. GNOME's built-in Night Light only exists under Mutter; niri has no such feature,
# so we use wlsunset, which warms the display through the wlr-gamma-control protocol that
# niri implements. (redshift/gammastep one-shot modes do NOT persist here: a Wayland
# compositor resets the gamma ramps the moment the client disconnects, so a long-lived
# process is required, not a fire-and-exit command.)
#
# "Constant 3100K" trick: wlsunset always interpolates between a day (high) and a night
# (low) temperature on a sunrise/sunset schedule, with no single-value mode. Setting the
# two temperatures one kelvin apart (3101 day, 3100 night) makes the schedule irrelevant:
# the output is ~3100K at every hour, the 1K transition being imperceptible. The sunrise/
# sunset times are therefore dummies, present only because wlsunset requires either a
# location or explicit times to start. To change the warmth, edit both temperatures
# together (and the matching 3100 in gnome-dconf.nix) so the two desktops stay in sync.
#
# Runs as a systemd user service bound to graphical-session.target with Restart=on-failure,
# the same pattern and rationale as niri-session.nix's services (a crash is logged and
# self-heals). Gated on the niri desktop, so it is inert under gnome/plasma; the osConfig
# read uses an `or` default for the standalone Home Manager path (README.md §5.4, §6).
{
  flake.modules.homeManager.niri =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";
    in
    {
      config = lib.mkIf onNiri {
        # On PATH for manual one-off tweaks (e.g. `wlsunset -T 4000 -t 4000`) while testing.
        home.packages = [ pkgs.wlsunset ];

        systemd.user.services.wlsunset = {
          Unit = {
            Description = "wlsunset color temperature (niri session, constant 3100K)";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          Install.WantedBy = [ "graphical-session.target" ];
          Service = {
            # -T day / -t night temps one kelvin apart => effectively constant 3100K (see
            # header). -S/-s are dummy times, required only so wlsunset has a schedule.
            ExecStart = "${pkgs.wlsunset}/bin/wlsunset -T 3101 -t 3100 -S 07:00 -s 19:00";
            Restart = "on-failure";
            RestartSec = 1;
          };
        };
      };
    };
}
