# GNOME per-user session settings (dconf). Two concerns, both keyed off system state:
#
#  1. Interface pinning (always): cursor and icon themes pinned to Adwaita, a 12-hour
#     (AM/PM) clock, plus fractional scaling enabled. The theme pin is the durable form of
#     the runtime fix after the KDE -> GNOME switch left Plasma's breeze_cursors/breeze
#     selected; GNOME ships only Adwaita, so the stale values produced a broken cursor and
#     missing icons. Pinning them means a session restart re-asserts a theme that is actually
#     installed.
#
#  2. Idle behavior (when my.power.preventIdle.enable): never auto-suspend, blank, or lock
#     from inactivity. The system-level half lives in power/idle.nix; this is the GNOME half.
#
# Gated on the GNOME desktop, so it does not bind under Plasma (KDE manages its own theming
# and idle via desktop/kde/plasma-config.nix). Switching the host to plasma leaves these inert;
# switching back to GNOME re-asserts them on the next activation.
#
# osConfig reads use `or` defaults: in the standalone Home Manager path (README.md §5.4) the
# injected osConfig stub carries only my.roles, not my.desktop / my.power, so a bare
# osConfig.my.desktop.environment would throw "attribute missing" and break the
# homeConfigurations output. Defaulting keeps standalone evaluating (desktop assumed GNOME,
# idle policy off unless a NixOS host opts in). See the convention note in README.md §6.
#
# Per-monitor display scale (e.g. 150% on a 4K panel) is deliberately NOT set here: it is
# hardware-specific and GNOME stores it in ~/.config/monitors.xml, which stays runtime state.
{
  flake.modules.homeManager.gnome-dconf =
    { osConfig, lib, ... }:
    let
      onGnome = (osConfig.my.desktop.environment or "gnome") == "gnome";
      preventIdle = osConfig.my.power.preventIdle.enable or false;
    in
    {
      config = lib.mkIf onGnome {
        dconf.settings = {
          "org/gnome/desktop/interface" = {
            cursor-theme = "Adwaita";
            icon-theme = "Adwaita";
            # 12-hour clock with AM/PM (GNOME's enum is "12h" | "24h"; 12h implies the AM/PM
            # suffix). Explicit so the top bar clock does not depend on the locale default.
            clock-format = "12h";
          };
          # Enables fractional scaling under Wayland, so non-integer scales (125/150/175%)
          # are offered and persist. Without this, GNOME only exposes 100%/200%.
          "org/gnome/mutter" = {
            experimental-features = [ "scale-monitor-framebuffer" ];
          };
          # Night Light: GNOME's built-in f.lux equivalent (the right choice on Wayland,
          # where third-party gamma tools like redshift/gammastep cannot drive Mutter).
          # Held constant at 2800K all day: a manual (non-automatic) schedule with equal
          # from/to is how GNOME expresses "always on" (the active window spans 24h).
          # Lower the temperature toward 2700 for warmer, raise toward 4700 for subtler.
          "org/gnome/settings-daemon/plugins/color" = {
            night-light-enabled = true;
            night-light-schedule-automatic = false;
            night-light-schedule-from = 0.0;
            night-light-schedule-to = 0.0;
            night-light-temperature = lib.hm.gvariant.mkUint32 2800;
          };
        }
        // lib.optionalAttrs preventIdle {
          # Never suspend on idle, on AC or battery ("nothing" = take no action).
          "org/gnome/settings-daemon/plugins/power" = {
            sleep-inactive-ac-type = "nothing";
            sleep-inactive-battery-type = "nothing";
            sleep-inactive-ac-timeout = 0;
            sleep-inactive-battery-timeout = 0;
            idle-dim = false; # do not dim the screen on idle either
          };
          # Never blank the screen (idle-delay 0 = never). uint32 per the schema.
          "org/gnome/desktop/session" = {
            idle-delay = lib.hm.gvariant.mkUint32 0;
          };
          # Never auto-activate the screensaver or lock from inactivity.
          "org/gnome/desktop/screensaver" = {
            idle-activation-enabled = false;
            lock-enabled = false;
          };
        };
      };
    };
}
