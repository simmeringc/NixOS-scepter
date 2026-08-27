# KDE Plasma 6 desktop. Two ways in, and they are not the same thing:
#
#   my.desktop.environment = "plasma"        Plasma IS the desktop. Brings SDDM.
#   my.desktop.extraSessions = [ "plasma" ]  Plasma is an EXTRA session at another
#                                            desktop's greeter. No SDDM -- the login
#                                            manager stays with `environment`.
#
# The second exists to measure KWin's colour management on this hardware without migrating;
# see subsystems/color-management/2026-08-26_kde-color-evaluation.md. Both options are
# declared in ../options.nix.
#
# SDDM is Plasma's native login manager. The Plasma session runs on Wayland (Plasma 6's
# default; KDE removes the X11 session in 6.8). The SDDM greeter is left on its default
# (X11) path, the stable choice on this NVIDIA host: flip
# services.displayManager.sddm.wayland.enable = true to put the greeter on Wayland too
# (still marked experimental upstream). Wayland text injection (Voxtype via dotool/ydotool/uinput,
# see ai/voxtype/voxtype.nix) is compositor-agnostic, so it works here the same as under niri, since
# Plasma 6 is also Wayland.
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      config = lib.mkMerge [
        # Plasma as THE desktop: it brings its own login manager.
        (lib.mkIf (config.my.desktop.environment == "plasma") {
          services = {
            displayManager.sddm.enable = true;
            desktopManager.plasma6.enable = true;
            # Keyboard layout for the greeter/session (same knob gnome/gnome.nix uses).
            xserver.xkb = {
              layout = "us";
              variant = "";
            };
          };
        })

        # Plasma as a session BESIDE another desktop, for evaluation without migrating.
        # Deliberately NOT enabling SDDM: the host's login manager belongs to whatever
        # `environment` is, and under niri that is greetd/tuigreet. Enabling both would give
        # two display managers racing for the VT. plasma6 on its own installs
        # `plasmawayland.desktop` into share/wayland-sessions, which is all the picker needs.
        (lib.mkIf
          (
            config.my.desktop.environment != "plasma"
            && builtins.elem "plasma" config.my.desktop.extraSessions
          )
          {
            services.desktopManager.plasma6.enable = true;
            services.displayManager.sddm.enable = lib.mkForce false;

            # plasma6.nix and niri.nix both set defaultSession unconditionally, so enabling
            # plasma beside another desktop is a definition conflict, not a preference. The
            # extra session must not claim the default: force it back to `environment`.
            # Safe for every value of the enum because each desktop's session file is named
            # after it ("niri", "gnome", "plasma"); a new desktop whose session name differs
            # from its enum value would need a mapping here.
            services.displayManager.defaultSession = lib.mkForce config.my.desktop.environment;
          }
        )
      ];
    };
}
