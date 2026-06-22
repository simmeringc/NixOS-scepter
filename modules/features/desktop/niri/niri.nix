# niri desktop (scrollable-tiling Wayland compositor). Active when my.desktop.environment =
# "niri". A selectable alternative to gnome/gnome.nix and kde/plasma.nix; the enum itself is
# declared in ../options.nix.
#
# programs.niri (nixpkgs) does the heavy lifting: it installs niri, registers the niri session
# for the display manager, and wires xdg portals (gnome + gtk, with screencast), gnome-keyring,
# the polkit framework, the swaylock PAM service, and dconf. It leaves XWayland off, so legacy
# X11-only apps need xwayland-satellite (add later only if a specific app needs it).
#
# This module owns just the system layer. The user session (the Noctalia shell, the niri
# config, and a polkit auth agent, which programs.niri does not provide) lives in
# niri-session.nix. The wallpaper is owned by Noctalia (app-managed state, README.md §6.3),
# not my.desktop.wallpaper.
#
# Login manager stays SDDM, shared with the plasma desktop and DE-neutral; programs.niri adds
# the niri entry to its session list. The NVIDIA Wayland environment is handled centrally by
# hardware/nvidia.nix, so nothing GPU-specific is needed here.
#
# Unlike plasma6 (which enables an X server implicitly), niri pulls in no X server, so SDDM
# would have no greeter backend (it requires either an X server or its experimental Wayland
# greeter). We enable services.xserver purely for the SDDM greeter: the X11 greeter is the
# stable choice on this NVIDIA host (same call plasma.nix documents). The niri session itself
# is pure Wayland, and programs.niri still keeps Xwayland off for apps (see header).
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      config = lib.mkIf (config.my.desktop.environment == "niri") {
        programs.niri.enable = true;

        services = {
          displayManager.sddm.enable = true;
          xserver = {
            enable = true; # greeter backend only; niri runs Wayland (see header)
            # Keyboard layout for the greeter/session (same knob gnome.nix and plasma.nix use).
            xkb = {
              layout = "us";
              variant = "";
            };
          };
        };
      };
    };
}
