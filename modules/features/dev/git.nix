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
            # Identity from the host's my.user (base/users.nix).
            user.name = osConfig.my.user.fullName;
            user.email = osConfig.my.user.email;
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

        programs.gh = {
          enable = true; # GitHub CLI

          # Open links through a transient user unit rather than a child process. gh runs
          # its browser command and WAITS for it; xdg-open on this desktop execs Brave,
          # and when Brave is not already running that exec is the whole browser, so
          # `gh auth login` blocks until Brave quits and never collects the token GitHub
          # has already approved (2026-09-03, first login after the reinstall). Brave's
          # stderr also landed in the terminal for the same reason. systemd-run returns
          # once the unit is started, and the browser lives in its own scope.
          settings.browser = "systemd-run --user --collect --quiet xdg-open";
        };
      };
    };
}
