# tmux terminal multiplexer (user app), declarative via Home Manager's programs.tmux.
#
# Prefix is left at the default C-b on purpose: rebinding to C-a shadows the shell's
# readline "beginning of line", which is a worse daily trade-off than two-key windows.
#
# Gated on the cli role (every interactive host wants it); reads it via osConfig.
# See modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.tmux =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.cli {
        programs.tmux = {
          enable = true;

          mouse = true; # click panes/windows, drag borders, wheel-scroll history
          keyMode = "vi"; # vi-style copy-mode motions (v to select, y to yank)
          baseIndex = 1; # windows/panes start at 1, matching the keyboard number row
          historyLimit = 100000; # deep scrollback; cheap at modern RAM sizes
          escapeTime = 10; # ms; low so ESC in nvim is snappy, but not 0 (flaky on some terms)
          terminal = "tmux-256color"; # correct terminfo for colors and italics inside tmux

          plugins = with pkgs.tmuxPlugins; [
            # Sane community defaults (UTF-8, focus events, faster repeat, etc).
            sensible

            # C-h/j/k/l moves seamlessly between tmux panes and vim/nvim splits, so the
            # multiplexer and the editor share one navigation muscle memory.
            vim-tmux-navigator

            # Session persistence: resurrect saves/restores windows, panes, and layouts;
            # continuum drives it automatically so a reboot does not lose the workspace.
            {
              plugin = resurrect;
              extraConfig = ''
                set -g @resurrect-strategy-nvim 'session'  # restore nvim sessions too
                set -g @resurrect-capture-pane-contents 'on'  # keep visible pane output
              '';
            }
            {
              plugin = continuum;
              extraConfig = ''
                set -g @continuum-restore 'on'       # auto-restore on tmux server start
                set -g @continuum-save-interval '10' # autosave every 10 minutes
              '';
            }
          ];

          # Hand-rolled config: truecolor passthrough, ergonomic keybindings, and a
          # Catppuccin Mocha status line written by hand (the upstream catppuccin v2 plugin
          # needs a fiddly module setup; inlining the palette is simpler and never breaks).
          extraConfig = ''
            # Truecolor (24-bit) so themes inside tmux match the host terminal.
            set -ga terminal-overrides ",*256col*:Tc"
            set -ga terminal-features ",*:RGB"

            # Reload this config without restarting the server.
            bind r source-file ~/.config/tmux/tmux.conf \; display "config reloaded"

            # Split keeping the current working directory; | and - are mnemonic for the
            # split orientation (| is a vertical bar, - a horizontal line).
            bind | split-window -h -c "#{pane_current_path}"
            bind - split-window -v -c "#{pane_current_path}"
            unbind '"'
            unbind %

            # New windows inherit the current directory too.
            bind c new-window -c "#{pane_current_path}"

            # Resize panes with prefix + H/J/K/L, repeatable (-r) for quick nudging.
            bind -r H resize-pane -L 5
            bind -r J resize-pane -D 5
            bind -r K resize-pane -U 5
            bind -r L resize-pane -R 5

            # vi-style visual select and yank in copy-mode.
            bind -T copy-mode-vi v send -X begin-selection
            bind -T copy-mode-vi y send -X copy-selection-and-cancel

            # --- Catppuccin Mocha status line (palette inlined) ---
            set -g status-position top
            set -g status-interval 5
            set -g status-style "bg=default,fg=#cdd6f4"

            set -g status-left-length 30
            set -g status-left "#[fg=#1e1e2e,bg=#89b4fa,bold] #S #[fg=#89b4fa,bg=default] "

            set -g status-right-length 40
            set -g status-right "#[fg=#a6adc8]%a %d %b  %H:%M  #[fg=#89b4fa,bold]#h "

            set -g window-status-current-format "#[fg=#cba6f7,bold] #I:#W "
            set -g window-status-format "#[fg=#6c7086] #I:#W "

            set -g pane-border-style "fg=#313244"
            set -g pane-active-border-style "fg=#89b4fa"
            set -g message-style "bg=#313244,fg=#cdd6f4"
          '';
        };
      };
    };
}
