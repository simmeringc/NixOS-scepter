# System-level idle backstop for my.power.preventIdle.enable. Tells logind to take no
# action on session idle, so nothing suspends the machine from inactivity even if a
# desktop's own idle handling is absent or misconfigured. The per-desktop session
# settings (desktop/gnome/gnome-dconf.nix, desktop/kde/plasma-config.nix,
# desktop/niri/noctalia-idle.nix) cover screen blank and auto-lock, which logind does not
# manage.
#
# We deliberately do NOT mask the sleep targets: manual suspend (menu, power button)
# stays available. Only the inactivity-triggered path is disabled.
{
  flake.modules.nixos.power =
    { config, lib, ... }:
    {
      config = lib.mkIf config.my.power.preventIdle.enable {
        services.logind.settings.Login.IdleAction = "ignore";
      };
    };
}
