# Home Manager baseline for the primary user: the framework plumbing for the homeManager
# class (state version and Home Manager self-management). Kept separate from the system
# baseline (base/). User apps and tools live in their own features (dev/, comms/, ai/),
# not here.
{
  flake.modules.homeManager.base = {
    home.stateVersion = "26.05";
    programs.home-manager.enable = true;
  };
}
