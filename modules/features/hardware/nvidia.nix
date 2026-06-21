# NVIDIA GPU support. Enable per host with my.hardware.nvidia.enable.
#
# This machine has an RTX 50-series (Blackwell) GPU. Blackwell requires the open kernel
# modules (open = true) and a recent driver, and Wayland (Hyprland) requires kernel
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
          # production = 595.80, which supports Blackwell. Switch to `.latest` only if a
          # newer driver is needed; `.production` is the stable choice.
          package = config.boot.kernelPackages.nvidiaPackages.production;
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
