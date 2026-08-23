# NVIDIA GPU support. Enable per host with my.hardware.nvidia.enable.
#
# This machine has an RTX 50-series (Blackwell) GPU. Blackwell requires the open kernel
# modules (open = true) and a recent driver, and Wayland sessions require kernel
# modesetting. The session variables are the standard Wayland-on-NVIDIA hints; mostly
# belt-and-suspenders with modern explicit-sync drivers, but harmless and recommended.
{
  flake.modules.nixos.nvidia =
    { config, lib, ... }:
    let
      cfg = config.my.hardware.nvidia;
    in
    {
      options.my.hardware.nvidia.enable =
        lib.mkEnableOption "NVIDIA GPU support (driver, modesetting, Wayland env)";

      config = lib.mkIf cfg.enable {
        # NVIDIA driver for Xorg and Xwayland.
        services.xserver.videoDrivers = [ "nvidia" ];

        # Userspace graphics stack (GL / Vulkan / VA-API).
        hardware.graphics.enable = true;

        hardware.nvidia = {
          modesetting.enable = true; # required for Wayland compositors
          open = true; # required for Blackwell (50-series): open kernel modules
          nvidiaSettings = true; # nvidia-settings GUI tool
          # Was `.production` (595.84) until 2026-08-23, when it hit a reproducible
          # Xid 109 CTX SWITCH TIMEOUT on this card: two byte-identical faults in two
          # hours, same channel 0x00000022 and same Info 0x31c01b each time, 22 and 59
          # minutes into a session, killing the game on both. The GPU never throttled
          # and never degraded (0 us on every slowdown counter), and NVRM raises the
          # fault itself, so the driver is the layer to move rather than Proton or the
          # frame rate.
          #
          # `.latest` is 610.57.04, a full branch ahead. Blackwell is new enough that a
          # production branch lagging the fix is the ordinary case. Revert to
          # `.production` if 610 is worse; either direction needs `nixos-rebuild boot`
          # and a reboot, because the kernel modules cannot swap while a session is
          # holding them.
          package = config.boot.kernelPackages.nvidiaPackages.latest;
        };

        # Wayland + NVIDIA environment hints.
        environment.sessionVariables = {
          GBM_BACKEND = "nvidia-drm";
          __GLX_VENDOR_LIBRARY_NAME = "nvidia";
          LIBVA_DRIVER_NAME = "nvidia";
          NVD_BACKEND = "direct";
        };
      };
    };
}
