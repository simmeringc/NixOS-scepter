# Zsh as the login shell. Cross-layer feature in one file: the system half makes zsh a
# valid login shell and assigns it to the user; the user half (programs.zsh via Home
# Manager) carries the interactive config. Split this way because the login shell must be
# enabled at the NixOS level (/etc/shells, completion wiring) while the rc config is
# per-user.
#
# Prompt: Powerlevel10k, loaded as a zsh plugin and configured by ~/.p10k.zsh (run
# `p10k configure` once after the first rebuild to generate it). Framework: oh-my-zsh for
# its plugin set (git aliases, sudo double-ESC, etc.). The fzf/zoxide/direnv hooks live in
# their own modules and attach themselves to this zsh automatically through Home Manager.
#
# This recreates the macOS setup. The mac-only plugins are dropped (no Homebrew, no macos
# plugin on Linux) and the duplicates are folded into native Home Manager equivalents:
#   z                      -> zoxide (dev/shell/shell-tools.nix) already binds `z`
#   zsh-autosuggestions    -> programs.zsh.autosuggestion below
#   zsh-syntax-highlighting -> programs.zsh.syntaxHighlighting below (sourced last by HM)
#
# Gated on the cli role: every interactive host (workstation or server) wants the shell.
# See modules/features/profiles/profiles.nix.
{
  # System: register zsh and make it the primary user's login shell.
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
        users.users.${config.my.user.name}.shell = pkgs.zsh;
      };
    };

  # User: the interactive zsh experience. Reads the system role via osConfig.
  flake.modules.homeManager.zsh =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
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

          # oh-my-zsh for its plugin set. Theme left empty: the prompt is Powerlevel10k,
          # loaded as a plugin below, not an omz theme. Only Linux-relevant plugins are kept
          # (macos/brew dropped); z/autosuggestions/syntax-highlighting are provided natively.
          oh-my-zsh = {
            enable = true;
            theme = "";
            plugins = [
              "git" # the familiar g* aliases (gst, gco, gcm, ...) and git completion
              "docker" # docker/compose completion and aliases (podman is docker-compatible)
              "sudo" # press ESC twice to prepend sudo to the current/last command
              "last-working-dir" # new shells open in the directory the last one left
            ];
          };

          # Powerlevel10k prompt, sourced as a plugin after oh-my-zsh. The config in
          # ~/.p10k.zsh (sourced at the end of initContent) drives the actual look.
          plugins = [
            {
              name = "powerlevel10k";
              src = pkgs.zsh-powerlevel10k;
              file = "share/zsh/themes/powerlevel10k/powerlevel10k.zsh-theme";
            }
          ];

          # Interactive replacements. Aliased here (not via each tool's module) so the whole
          # set is visible in one place. bat passes through untouched when piped, so aliasing
          # cat is safe; eza is only ever interactive.
          shellAliases = {
            ls = "eza --group-directories-first --icons=auto";
            ll = "eza -l --group-directories-first --icons=auto --git";
            la = "eza -la --group-directories-first --icons=auto --git";
            tree = "eza --tree --icons=auto";
            cat = "bat --paging=never";
            lg = "lazygit"; # git TUI (dev/lazygit.nix)
            dc = "docker compose"; # carried over from the macOS config
            # Strip globbing from the yt line. A bare URL is a glob to zsh: the ? in
            # "watch?v=..." matches no file, and NOMATCH makes that a hard error before
            # yt ever runs. noglob turns it off for this command only, so URLs need no
            # quoting. This must stay an alias rather than move into the function: the
            # expansion happens in the caller, before the function is entered. Home
            # Manager emits shellAliases after initContent, so this is defined after
            # yt() is parsed; the reverse order would eat the function definition.
            yt = "noglob yt";
            # Rebuild this machine, then restart the bar so the login oneshots re-run
            # against the new generation. && on purpose: a failed build must not
            # restart the shell into a half-deployed state.
            nr = "sudo nixos-rebuild switch --flake ~/nixos#nixos-scepter && systemctl --user restart noctalia-shell";
            # Claude Code with no permission prompts. Removed in 80b67f8 on the theory that
            # auto mode covered it; it does not. Auto mode still gates the irreversible work
            # (history rewrites, nixos-rebuild switch), which is the work this alias exists
            # for. Reach for `claude` by default and this when a session needs the whole rope.
            clauded = "claude --dangerously-skip-permissions";
            # Pick a past session back up from the resume picker. Short because
            # reattaching is the most common way a session starts.
            cr = "claude --resume";
          };

          # initContent ordering matters for Powerlevel10k:
          #   mkBefore -> the instant-prompt block must sit near the top, before anything
          #              prints, so the prompt paints immediately on shell start. The
          #              docker-completion chmod also lives here: it must run before oh-my-zsh
          #              sources the docker plugin, and is silent so it is safe in the preamble.
          #   default  -> small shell options.
          #   mkAfter  -> source the vendored p10k config after the theme plugin has loaded.
          initContent = lib.mkMerge [
            (lib.mkBefore ''
              # Enable Powerlevel10k instant prompt. Keep above everything that may print.
              if [[ -r "''${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-''${(%):-%n}.zsh" ]]; then
                source "''${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-''${(%):-%n}.zsh"
              fi

              # Make the oh-my-zsh docker-plugin completion cache writable before omz loads.
              # That plugin refreshes ~/.cache/oh-my-zsh/completions/_docker on every start by
              # copying the bundled completion; our `docker` is podman's dockerCompat shim
              # (virtualization/podman.nix), whose 5.x version always trips the plugin's legacy
              # `cp` branch, which copies the read-only (0444) store file. The cached copy then
              # inherits 0444, so the next `cp` fails with a "Permission denied" that prints to
              # the console and trips p10k's instant-prompt "console output" warning. Pre-chmod
              # makes the in-place overwrite succeed silently (and keeps it 0644 thereafter).
              # Silent, so it is safe to run inside the instant-prompt preamble.
              [[ -f "''${XDG_CACHE_HOME:-$HOME/.cache}/oh-my-zsh/completions/_docker" ]] && \
                chmod u+w "''${XDG_CACHE_HOME:-$HOME/.cache}/oh-my-zsh/completions/_docker" 2>/dev/null
              true
            '')
            ''
              setopt AUTO_CD          # `foo` with no command cds into ./foo
              setopt INTERACTIVE_COMMENTS  # allow # comments when typing interactively
              zstyle ':bracketed-paste-magic' active-widgets '.self-*'

              # yt: yt-dlp with an optional quality word in front of the URL. A plain
              # alias could not do this (the token has to be read, not just prefixed),
              # and the low default makes overriding a per-call habit. Everything else
              # (output directory, 360p default, metadata) is config, not flags: see
              # modules/features/media/yt-dlp.nix. Any other args pass straight through.
              #   yt <url>          360p, the configured default
              #   yt 1080 <url>     that height instead; any number works
              #   yt max <url>      best available (resets the sort to yt-dlp's own)
              #   yt audio <url>    mp3, no video
              yt() {
                local h
                # The PO token provider (media/bgutil-pot.nix) is what makes an anonymous
                # YouTube download work at all, and it has no business listening on a port
                # the rest of the time, so it runs only for the length of a download. The
                # marker files count invocations in flight: two terminals downloading at
                # once must not stop the server out from under each other, so the last one
                # out turns off the light. They live under XDG_RUNTIME_DIR so a shell that
                # dies without cleaning up cannot strand the service past logout.
                local potdir="''${XDG_RUNTIME_DIR:-/tmp}/yt-pot"
                local marker="$potdir/$$"
                mkdir -p "$potdir" && : > "$marker"
                if ! systemctl --user start bgutil-pot.service; then
                  rm -f "$marker"
                  print -u2 "yt: PO token provider would not start; YouTube will 403"
                  return 1
                fi
                {
                  case $1 in
                    audio|mp3) shift; yt-dlp -x --audio-format mp3 "$@" ;;
                    max|best)  shift; yt-dlp --format-sort-reset "$@" ;;
                    <->)       h=$1; shift; yt-dlp -S "res:$h" "$@" ;;
                    *)         yt-dlp "$@" ;;
                  esac
                } always {
                  # `always` so a Ctrl-C mid-download still shuts the provider down.
                  rm -f "$marker"
                  if [[ -z $(print -rn -- "$potdir"/*(N)) ]]; then
                    systemctl --user stop bgutil-pot.service
                  fi
                }
              }
            ''
            (lib.mkAfter ''
              # Window/tab title = the current directory, so each shell is identifiable by its
              # project in window switchers (niri overview on Mod+D, the Noctalia window list on
              # Mod+Tab). Overrides oh-my-zsh's default "%n@%m:%~": user@host is identical across
              # all our shells, so it only wastes title width and pushes the useful cwd toward
              # truncation; "%~" leads with the directory instead. While a command runs, oh-my-zsh
              # already retitles to that command, so busy shells advertise what they are doing.
              # Must be set AFTER oh-my-zsh's termsupport.zsh (it assigns the default at load), so
              # this lives in the post-omz mkAfter block; its precmd re-reads the var each prompt.
              ZSH_THEME_TERM_TITLE_IDLE="%~"

              # Prompt config: vendored from `p10k configure` and sourced read-only from the
              # store, so this committed file is the single source of truth and the prompt is
              # byte-identical on every machine. We don't tune p10k past the initial wizard;
              # to change it, run `p10k configure` (it applies live in that shell), then copy
              # the resulting ~/.p10k.zsh over this file and commit. No ~/.p10k.zsh is needed
              # at runtime, so none is symlinked.
              source ${./p10k.zsh}
            '')
          ];
        };
      };
    };
}
