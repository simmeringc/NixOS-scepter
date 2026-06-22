# KDE Plasma 6 desktop. Active when my.desktop.environment = "plasma". A selectable
# alternative to gnome/gnome.nix; the option itself is declared in ../options.nix.
#
# SDDM is Plasma's native login manager. The Plasma session runs on Wayland (Plasma 6's
# default; KDE removes the X11 session in 6.8). The SDDM greeter is left on its default
# (X11) path, the stable choice on this NVIDIA host: flip
# services.displayManager.sddm.wayland.enable = true to put the greeter on Wayland too
# (still marked experimental upstream). Keystroke injection for Handy stays the same as
# under GNOME (dotool via uinput; see ai/handy.nix), since this is also Wayland.
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      config = lib.mkIf (config.my.desktop.environment == "plasma") {
        services = {
          displayManager.sddm.enable = true;
          desktopManager.plasma6.enable = true;
          # Keyboard layout for the greeter/session (same knob gnome/gnome.nix uses).
          xserver.xkb = {
            layout = "us";
            variant = "";
          };
        };
      };
    };
}
