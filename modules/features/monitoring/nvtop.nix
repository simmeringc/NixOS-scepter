# nvtop: per-process GPU monitor (utilization, memory, per-PID usage) in a TUI. The .full
# package covers this box's NVIDIA plus AMD; on a GPU-less host it simply reports no devices,
# so it is harmless to install unconditionally rather than gate on my.hardware.nvidia.
#
# Basic NVIDIA stats need no package at all: nvidia-smi ships with the driver
# (my.hardware.nvidia). nvtop adds the per-process, multi-vendor TUI on top.
#
# Gated on the cli role; reads it via osConfig. See modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.nvtop =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.cli {
        home.packages = [ pkgs.nvtopPackages.full ];
      };
    };
}
