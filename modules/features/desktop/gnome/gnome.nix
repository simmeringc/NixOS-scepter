# GNOME desktop (Wayland via GDM). Active when my.desktop.environment = "gnome".
# GNOME 50 dropped the X11 session, so this runs on Wayland; services.xserver.enable
# below only provides Xwayland for legacy X11 apps, it is not an X11 GNOME session.
# The option itself is declared in options.nix.
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      config = lib.mkIf (config.my.desktop.environment == "gnome") {
        services = {
          xserver = {
            enable = true;
            xkb = {
              layout = "us";
              variant = "";
            };
          };
          displayManager.gdm.enable = true;
          desktopManager.gnome.enable = true;
        };
      };
    };
}
