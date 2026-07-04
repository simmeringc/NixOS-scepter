# Performance monitoring: a small set of TUI system/GPU/network monitors.
#
# These are interactive, always-wanted companions for a power user (like shell-tools),
# so they install at the user level and gate on the cli role: every interactive host
# gets them, headless or graphical. nvtop is GPU-oriented and simply reports no devices
# on a GPU-less host, so it is harmless to include here rather than gating it separately.
#
# Basic NVIDIA stats need no package: nvidia-smi ships with the driver (my.hardware.nvidia).
# For an always-on web dashboard with history, add services.netdata (nixos class) later.
#
# Gated on the cli role; reads it via osConfig. See modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.monitoring =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.cli {
        home.packages = with pkgs; [
          btop # all-in-one TUI: CPU, memory, disks, network, processes (and GPU)
          nvtopPackages.full # per-process GPU monitor; .full covers this box's NVIDIA + AMD GPUs
          lm_sensors # `sensors` for temps/fans; also btop's temperature backend
          bandwhich # per-process network bandwidth (which process is using the network)
        ];
      };
    };
}
