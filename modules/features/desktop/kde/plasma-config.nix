# KDE Plasma per-user session settings, via plasma-manager (programs.plasma.*). The KDE
# counterpart of desktop/gnome/gnome-dconf.nix: when my.power.preventIdle.enable is set, KDE
# never auto-suspends, blanks, dims, or locks from inactivity, and the power profile is
# pinned to performance to match my.power.performance.enable (powerdevil reads the same
# power-profiles-daemon that power/performance.nix forces).
#
# plasma-manager is the declarative programs.* module for KDE (README.md §6 prefers such a
# module over hand-written config), and it seeds defaults while leaving KDE's System
# Settings able to edit them, so it does not hit README.md §6.3's read-only-symlink caveat.
# The module is wired into Home Manager in mkHost.nix and home.nix.
#
# Gated on the Plasma desktop, so it is inert under GNOME. osConfig reads use `or` defaults
# for the standalone Home Manager path, same reason as gnome-dconf.nix (README.md §5.4, §6).
#
# Wide-gamut sRGB clamp (this host's LG is ~95% DCI-P3): KWin does this natively via each
# display's "Color Profile Source". Set to EDID (or "Built-in", the default since Plasma 6.4),
# KWin reads the panel's real primaries and gamut-maps sRGB into them, so sRGB content is not
# oversaturated. This is the mature KWin replacement for GNOME's mutter sdr-native, which was a
# no-op on this NVIDIA host (the old desktop/gnome/gnome-color-mode.nix, now removed).
# It is intentionally NOT managed here: the setting lives in ~/.config/kwinoutputconfig.json,
# which is JSON keyed by a hardware-specific output id and rewritten by KWin on every display
# change, i.e. app-managed state (README.md §6.3). Forcing it from Nix would fight KWin, and
# plasma-manager only writes KConfig INI, not that JSON. If a display still looks oversaturated,
# set Color Profile Source = EDID once in System Settings -> Display & Monitor -> Display
# Configuration; the choice persists.
{
  flake.modules.homeManager.plasma =
    { osConfig, lib, ... }:
    let
      onPlasma = (osConfig.my.desktop.environment or "gnome") == "plasma";
      preventIdle = osConfig.my.power.preventIdle.enable or false;
      performance = osConfig.my.power.performance.enable or false;
    in
    {
      config = lib.mkIf onPlasma {
        programs.plasma = {
          enable = true;

          powerdevil.AC = lib.mkMerge [
            (lib.mkIf preventIdle {
              autoSuspend.action = "nothing";
              turnOffDisplay.idleTimeout = "never";
              dimDisplay.enable = false;
            })
            (lib.mkIf performance {
              powerProfile = "performance";
            })
          ];

          kscreenlocker = lib.mkIf preventIdle {
            autoLock = false;
            lockOnResume = false;
          };

          # Night Color: KDE's built-in f.lux equivalent (the GNOME Night Light counterpart).
          # Constant mode holds the screen at 3100K all day (KWin uses the night temperature
          # as the fixed value), matching the GNOME side (desktop/gnome/gnome-dconf.nix).
          kwin.nightLight = {
            enable = true;
            mode = "constant";
            temperature.night = 3100;
          };

          # 12-hour clock with AM/PM. KDE's digital clock has no global toggle: the only
          # per-widget knob (programs.plasma.panels.*.widgets digitalclock time.format = "12h")
          # would require declaring panels here, which replaces the whole (currently unmanaged,
          # default) panel layout. Instead we pin Plasma's region time format to a 12h locale;
          # the digital clock in its default "use region defaults" mode then renders 12h AM/PM.
          # en_US matches the system locale (base/locale.nix), so this only makes the existing
          # default explicit and durable. Caveat: if the clock widget was manually switched to
          # 24h, reset it to "use region defaults" in its settings for this to take effect.
          configFile."plasma-localerc"."Formats"."LANG" = "en_US.UTF-8";
        };
      };
    };
}
