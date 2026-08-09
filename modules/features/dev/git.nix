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

          # Repo-scoped hooks for ~/nixos only: its versioned .githooks/ (the
          # gitleaks secret gate) becomes core.hooksPath via includeIf, so every
          # clone path and every agent commit goes through the scan. Deliberately
          # NOT a global hooksPath, which would silently disable other repos' own
          # hooks. (git-hooks.nix, the flake-input alternative, was skipped: it
          # only arms inside the dev shell, and agent commits happen outside it.)
          includes = [
            {
              condition = "gitdir:~/nixos/";
              contents.core.hooksPath = "~/nixos/.githooks";
            }
          ];
        };

        programs.gh.enable = true; # GitHub CLI
      };
    };
}
