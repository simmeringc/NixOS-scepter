# GNOME per-user session settings (dconf). Pins the cursor and icon themes and enables
# fractional-scaling support, so a session restart cannot silently fall back to a theme
# that is not installed.
#
# This is the durable form of the runtime fixes applied after the KDE -> GNOME switch:
# Plasma had left `breeze_cursors`/`breeze` selected in dconf, and GNOME ships only
# Adwaita, so those stale values produced a broken cursor and missing icons. Pinning them
# here means any future desktop restart re-asserts a theme that is actually installed.
#
# Gated on the GNOME desktop via osConfig, so it does NOT bind under Plasma. Switching the
# host to my.desktop.environment = "plasma" leaves KDE free to manage its own theming
# (Plasma ships and selects breeze itself); switching back to GNOME re-asserts these on the
# next activation. That symmetry is the point: the pins fix GNOME without fighting KDE.
#
# Per-monitor display scale (e.g. 150% on a 4K panel) is deliberately NOT set here: it is
# hardware-specific and GNOME stores it in ~/.config/monitors.xml, which stays runtime
# state rather than something baked per-host into the config.
{
  flake.modules.homeManager.gnome-dconf =
    { osConfig, lib, ... }:
    {
      config = lib.mkIf (osConfig.my.desktop.environment == "gnome") {
        dconf.settings = {
          "org/gnome/desktop/interface" = {
            cursor-theme = "Adwaita";
            icon-theme = "Adwaita";
          };
          # Enables fractional scaling under Wayland, so non-integer scales (125/150/175%)
          # are offered and persist. Without this, GNOME only exposes 100%/200%.
          "org/gnome/mutter" = {
            experimental-features = [ "scale-monitor-framebuffer" ];
          };
        };
      };
    };
}
