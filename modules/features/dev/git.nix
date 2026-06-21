# Git and the GitHub CLI (gh), user-level via Home Manager.
# Gated on the cli role (every interactive host wants it); reads it via osConfig.
# See modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.git =
    { osConfig, lib, ... }:
    {
      config = lib.mkIf osConfig.my.roles.cli {
        programs.git = {
          enable = true;
          # settings is the freeform git config (the former userName/extraConfig options).
          settings = {
            user.name = "Conner Simmering";
            user.email = "personal@example.com";
            init.defaultBranch = "main";
          };
        };

        programs.gh.enable = true; # GitHub CLI
      };
    };
}
