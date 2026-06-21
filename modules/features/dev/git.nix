# Git and the GitHub CLI (gh), user-level via Home Manager.
{
  flake.modules.homeManager.git = {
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
}
