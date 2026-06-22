# Modern CLI tooling: the interactive ergonomics layer that sits on top of zsh. Grouped
# as one "aspect" because these are small, always-wanted companions to the shell rather
# than standalone apps, and each auto-hooks into zsh via Home Manager's integrations.
#
#   fzf     fuzzy finder: Ctrl-R history search, Ctrl-T file picker, Alt-C cd
#   zoxide  `z foo` jumps to your most-used directories (frecency)
#   eza     ls replacement (icons, git status) - aliased in the zsh module
#   bat     cat replacement with syntax highlighting - aliased in the zsh module
#   direnv  auto-loads per-project envs/devshells on cd (nix-direnv for flake shells)
#   fd/rg   fast find/grep, also the backends fzf prefers
#
# Gated on the cli role (every interactive host wants it); reads it via osConfig.
# See modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.shell-tools =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.cli {
        programs = {
          # Fuzzy finder. enableZshIntegration (default) binds Ctrl-R/Ctrl-T/Alt-C.
          fzf.enable = true;

          # Smart cd. Provides `z`/`zi`; integration adds the directory-tracking hook.
          zoxide.enable = true;

          # ls replacement. icons = "auto" shows glyphs only on a real terminal; git
          # annotates tracked files. Aliases that use it live in the zsh module.
          eza = {
            enable = true;
            icons = "auto";
            git = true;
          };

          # cat replacement with paging and highlighting.
          bat.enable = true;

          # fd: fast, gitignore-aware find; also fzf's preferred file source.
          fd.enable = true;

          # Per-directory environments. nix-direnv caches flake devshells so `cd` into a
          # project drops you into its shell instantly and reuses the evaluation.
          direnv = {
            enable = true;
            nix-direnv.enable = true;
          };
        };

        # ripgrep has no shell integration to wire, so it is just a package.
        home.packages = [ pkgs.ripgrep ];
      };
    };
}
