# Zsh as the login shell. Cross-layer feature in one file: the system half makes zsh a
# valid login shell and assigns it to the user; the user half (programs.zsh via Home
# Manager) carries the interactive config. Split this way because the login shell must be
# enabled at the NixOS level (/etc/shells, completion wiring) while the rc config is
# per-user.
#
# Starship (the prompt) and the fzf/zoxide/direnv hooks live in their own modules and
# attach themselves to this zsh automatically through Home Manager's integrations.
#
# Gated on the cli role: every interactive host (workstation or server) wants the shell.
# See modules/features/profiles/profiles.nix.
{
  # System: register zsh and make it simmeringc's login shell.
  flake.modules.nixos.zsh =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf config.my.roles.cli {
        # Installs zsh, writes /etc/zshrc, and enables global completion so the shell is a
        # first-class citizen (and a valid entry in /etc/shells for login/mosh/ssh).
        programs.zsh.enable = true;
        users.users.simmeringc.shell = pkgs.zsh;
      };
    };

  # User: the interactive zsh experience. Reads the system role via osConfig.
  flake.modules.homeManager.zsh =
    { osConfig, lib, ... }:
    {
      config = lib.mkIf osConfig.my.roles.cli {
        programs.zsh = {
          enable = true;

          autosuggestion.enable = true; # greyed-out inline completion from history
          syntaxHighlighting.enable = true; # color commands as you type (red = not found)
          enableCompletion = true; # tab completion (compinit)

          history = {
            size = 100000; # in-memory history entries
            save = 100000; # entries persisted to disk
            ignoreDups = true; # collapse consecutive duplicates
            ignoreSpace = true; # a leading space keeps a command out of history
            share = true; # all live shells share one history, written immediately
            extended = true; # record timestamps with each entry
          };

          # Interactive replacements. Aliased here (not via each tool's module) so the whole
          # set is visible in one place. bat passes through untouched when piped, so aliasing
          # cat is safe; eza is only ever interactive.
          shellAliases = {
            ls = "eza --group-directories-first --icons";
            ll = "eza -l --group-directories-first --icons --git";
            la = "eza -la --group-directories-first --icons --git";
            tree = "eza --tree --icons";
            cat = "bat --paging=never";
            lg = "lazygit"; # git TUI (dev/lazygit.nix)
          };

          # initContent is the current Home Manager hook (replaced initExtra). Keep it small:
          # the heavy lifting is done by options above and the integration modules.
          initContent = ''
            setopt AUTO_CD          # `foo` with no command cds into ./foo
            setopt INTERACTIVE_COMMENTS  # allow # comments when typing interactively
          '';
        };
      };
    };
}
