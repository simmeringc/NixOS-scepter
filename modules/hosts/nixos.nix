# Host: nixos (this machine). Thin composer built through flake.lib.mkHost: it declares
# the hardware scan, the profile, and which host-specific my.* options to flip. All the
# cross-host wiring (Home Manager integration, importing the module tree) lives in
# modules/hosts/mkHost.nix. See README.md §10.
#
# Named `nixos.nix` (not default.nix): in the dendritic convention `default.nix` and
# `flake.nix` are entry points and are not treated as modules. This file is a module.
{ config, ... }:
{
  flake.nixosConfigurations.nixos = config.flake.lib.mkHost {
    hostname = "nixos";
    hardware = ../../hardware/nixos.nix;
    modules = [
      {
        # Workstation profile: desktop + GUI apps + full dev toolchain. This is what turns
        # on audio, fonts, the apps, the editor/terminal, etc. via the role mechanism
        # (modules/features/profiles/profiles.nix).
        my.profiles.workstation.enable = true;

        # Host hardware and services. These are explicit per host, not implied by the
        # profile (another workstation may have no NVIDIA GPU, no VMs, etc.).
        my.hardware.nvidia.enable = true; # RTX 50-series (Blackwell)
        my.hardware.bluetooth.enable = true; # BlueZ stack (pair the MX Master mouse, etc.)
        my.hardware.logitech.enable = true; # Solaar + receiver support for the MX Master
        my.network.tailscale.enable = true; # mesh VPN; run `sudo tailscale up` once after rebuild
        my.network.mosh.enable = true; # roaming-resilient SSH for remote sessions

        # Virtualization stack: full VMs (any OS, kernel-level isolation) and the
        # lightweight container tier. See modules/features/virtualization/.
        my.virtualization.libvirt.enable = true; # QEMU/KVM VMs; then `virsh net-start default` once
        my.virtualization.podman.enable = true; # rootless Podman containers (Docker-compatible)

        # The workstation profile already defaults this to "gnome"; stated explicitly for
        # clarity. Set "plasma" for KDE Plasma 6.
        my.desktop.environment = "gnome";

        # Gamut-map sRGB onto the wide-gamut LG panel so colors are not oversaturated, via
        # GNOME 50's mutter sdr-native color mode (desktop/gnome/gnome-color-mode.nix).
        # Experimental on NVIDIA; harmless if it ends up a no-op.
        my.desktop.gnome.srgbColorMode.enable = true;

        # input-remapper: GUI keyboard remapper (the Karabiner-style tool). Used to work out
        # the Cmd-style copy/paste remap: record a key by pressing it in the GUI (doubles as
        # a visualizer), then assign the output. See desktop/input-remapper.nix.
        my.desktop.inputRemapper.enable = true;

        # On-screen keyboard input monitor (showmethekey + wev). Lighter diagnostic, kept
        # available but off; input-remapper's record view covers the same need more nicely.
        my.desktop.keyboardMonitor.enable = false;

        # Desktop power policy (see modules/features/power/). This workstation stays awake
        # and at full speed: always the high-performance profile, and never auto-suspend,
        # blank, or lock from inactivity. Applies under whichever desktop is active.
        my.power.performance.enable = true;
        my.power.preventIdle.enable = true;
      }
    ];
  };
}
