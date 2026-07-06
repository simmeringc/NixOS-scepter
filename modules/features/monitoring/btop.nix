# btop: all-in-one resource monitor (CPU, memory, disks, network, processes, and GPU) in
# one TUI. The default "dashboard" of this monitoring set.
#
# Uses the programs.btop Home Manager module rather than a bare package (README.md §6.3:
# prefer a programs.* module so config is declarative and there is a place for settings).
# lm-sensors is btop's temperature backend and ships in its own file beside this one.
# (A future always-on web dashboard with history would be services.netdata, nixos class.)
#
# Gated on the cli role, so every interactive host gets it, headless or graphical; reads it
# via osConfig. See modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.btop =
    {
      osConfig,
      lib,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.cli {
        programs.btop.enable = true;
      };
    };
}
