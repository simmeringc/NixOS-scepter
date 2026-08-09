# lazygit: terminal UI for git (user app), declarative via Home Manager's programs.lazygit.
# A keyboard-driven TUI for staging hunks, committing, branching, stashing, and (the reason
# to reach for it) painless interactive rebase, without leaving the terminal.
#
# settings maps to lazygit's config.yml. Nerd Font icons are turned on (the JetBrainsMono
# Nerd Font from desktop/fonts.nix renders them) and the theme is Catppuccin Mocha to match
# the desktop's Catppuccin theming (niri + Noctalia). The `lg` shorthand is aliased in the
# zsh module, where all aliases live (dev/shell/zsh.nix).
#
# Gated on the cli role (every interactive host wants it); reads it via osConfig.
# See modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.lazygit =
    { osConfig, lib, ... }:
    {
      config = lib.mkIf osConfig.my.roles.cli {
        programs.lazygit = {
          enable = true;

          settings = {
            gui = {
              # "3" matches the Nerd Fonts v3 packaging (nerd-fonts.jetbrains-mono).
              nerdFontsVersion = "3";

              # Catppuccin Mocha (blue accent), the upstream theme palette inlined.
              theme = {
                activeBorderColor = [
                  "#89b4fa"
                  "bold"
                ];
                inactiveBorderColor = [ "#a6adc8" ];
                optionsTextColor = [ "#89b4fa" ];
                selectedLineBgColor = [ "#313244" ];
                cherryPickedCommitBgColor = [ "#45475a" ];
                cherryPickedCommitFgColor = [ "#89b4fa" ];
                unstagedChangesColor = [ "#f38ba8" ];
                defaultFgColor = [ "#cdd6f4" ];
              };
            };
          };
        };
      };
    };
}
