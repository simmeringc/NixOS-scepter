# GNOME desktop (X11 via GDM). Active when my.desktop.environment = "gnome".
# Kept in the tree as a fallback even when another desktop is selected, so switching
# back is a one-line change in the host. The option itself is declared in options.nix.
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
