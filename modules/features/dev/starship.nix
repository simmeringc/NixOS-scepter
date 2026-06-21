# Starship prompt (user app). Cross-shell prompt that renders git state, the active Nix
# shell, command duration, and exit status. Home Manager's enableZshIntegration (on by
# default) appends the `eval "$(starship init zsh)"` hook to the zsh rc, so this plugs
# into the zsh module with no wiring here.
#
# Icons (git branch glyph, etc.) need a Nerd Font; that is provided by desktop/fonts.nix
# and selected in Ghostty. Without it the prompt still works, just with fallback glyphs.
#
# Gated on the cli role (every interactive host wants it); reads it via osConfig.
# See modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.starship =
    { osConfig, lib, ... }:
    {
      config = lib.mkIf osConfig.my.roles.cli {
        programs.starship = {
          enable = true;

          # settings maps to starship.toml. Kept close to the sensible defaults; only a few
          # tweaks for a terminal that is often inside tmux and Nix shells.
          settings = {
            add_newline = true; # blank line between prompts for breathing room

            # Show how long the last command took once it crosses a threshold.
            cmd_duration = {
              min_time = 2000; # ms
              format = "took [$duration]($style) ";
            };

            # Nix shell indicator: makes "am I in a devshell?" obvious at a glance.
            nix_shell = {
              format = "via [$symbol$state]($style) ";
              symbol = "❄️ ";
            };
          };
        };
      };
    };
}
