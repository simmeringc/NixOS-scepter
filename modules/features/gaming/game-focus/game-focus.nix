# Scope a game's keyboard grab, audio, and dictation to whether it is actually focused, so a
# game behaves the way it does on Windows: sealed while you are in it, silent while you are
# not, and left deliberately rather than by accident.
#
# Three grabbers steal keys from a game on this machine, on two different layers, and only
# one of them is reachable from the compositor:
#
#   - niri's own binds. Suppressed by gamescope holding a shortcut inhibitor (gaming/
#     gamescope.nix explains why gamescope is the only thing that can hold one here).
#   - voxtype's Left Ctrl push-to-talk and its middle-mouse trigger (ai/voxtype/). These read
#     evdev directly, BELOW the Wayland session, so no compositor or client mechanism touches
#     them. Crouching would otherwise start dictation, duck the game's audio to listen, and
#     type the transcript into the game. Stopping the units is the only fix.
#   - xremap's Caps->Hyper and Alt+arrow rewrites (input/mac-keys.nix), also evdev. Left
#     alone deliberately: Caps stays Hyper everywhere, which is what makes Hyper+Escape a
#     door no game can claim.
#
# The daemon is a niri event-stream watcher, not a mode. There is no "game mode" flag to get
# out of sync, because the desktop's own state (focused window, overview open) is the state.
# Concurrent games therefore need no special case at all: whichever is focused is the one
# that grabs and the one that makes sound.
#
# The overview is the subtle part, and the reason this cannot be pure config: opening it does
# NOT move focus off the game, so the grab would follow you into the overview and leave the
# desktop unusable. The watcher releases the grab when the overview opens over a game and
# retakes it when the overview closes back onto it. See game-focus.py for the mechanism and
# docs/gaming-keybind-isolation_08-13-26.md for the evidence behind the design.
#
# Cross-layer (README.md §5.3): the options are nixos-class so the host sets them in one
# place, the daemon is homeManager-class because it is a per-session user service that needs
# NIRI_SOCKET and drives `systemctl --user`. It needs no privileges beyond the session's own.
{
  # ---- Options: host-facing, read by the Home Manager layer below via osConfig ----
  flake.modules.nixos.game-focus =
    { lib, ... }:
    {
      options.my.gaming.gameFocus = {
        enable = lib.mkEnableOption "scoping a game's keyboard grab, audio, and dictation to focus";

        isolateFullscreen = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Treat ANY fullscreen window as something to seal off, not just the app-ids
            below. Fullscreen is the honest signal for "I am immersed in this thing", so it
            covers a game the patterns miss, a video, an emulator, anything.

            niri's IPC has no is_fullscreen field, so this is inferred from geometry: a
            window is fullscreen when it is exactly its output's logical size. A merely
            maximized window never matches, because layout gaps and the shell's exclusive
            zones always take a few pixels off. The comparison is per output, since the
            desktops plugin parks workspaces on Virtual-1 at a different logical size.

            The trade-off worth knowing: a fullscreen video also counts, so its audio mutes
            when you tab away and dictation stops while it is focused. Set false to go back
            to matching app-ids only.
          '';
        };

        appIdPatterns = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [
            # Deliberately UNANCHORED. gamescope's window reports app-id
            # ".gamescope-wrapped", not "gamescope": the Nix wrapper's name leaks through,
            # so "^gamescope$" matches nothing and silently disables the feature.
            "gamescope"
            # A Proton game's WM_CLASS through xwayland-satellite, e.g. steam_app_4986460.
            "^steam_app_"
          ];
          description = ''
            Regexes matched against a window's app-id to decide whether it is a game.
            A wrong pattern disables the whole feature silently, with the daemon running
            and simply never seeing a game, so check new cases against
            `niri msg --json windows` rather than assuming.
          '';
        };

        pauseUnits = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [
            "voxtype.service"
            "voxtype-middle-ptt.service"
          ];
          description = ''
            systemd user units stopped while a game is focused and started when it is not.
            These are the evdev-level grabbers that no compositor mechanism can suppress.
            Restored on daemon exit, including a crash, so dictation cannot stay dead.
          '';
        };
      };
    };

  # ---- The watcher itself: one user service for the niri session ----
  flake.modules.homeManager.game-focus =
    {
      config,
      lib,
      pkgs,
      osConfig,
      ...
    }:
    let
      cfg = osConfig.my.gaming.gameFocus or { };

      # The ONLY binds niri keeps while a game is focused. Everything else in config.kdl is
      # dropped, so Mod+W cannot close the game and Mod+arrows cannot tile it. Hyper is the
      # escape hatch because it is four modifiers and no game can bind it. Media keys stay
      # because they are useful mid-game and no game claims them.
      gameBinds = pkgs.writeText "niri-game-binds.kdl" ''
        binds {
            // #"Gaming"
            Mod+Ctrl+Alt+Shift+Escape hotkey-overlay-title="Leave Game [Hyper+Escape]" { toggle-overview; }
            Mod+Ctrl+Alt+Shift+G hotkey-overlay-title="Force-release Keyboard Grab [Hyper+G]" { toggle-keyboard-shortcuts-inhibit; }

            XF86AudioRaiseVolume hotkey-overlay-title="Volume Up"   { spawn "wpctl" "set-volume" "@DEFAULT_AUDIO_SINK@" "5%+"; }
            XF86AudioLowerVolume hotkey-overlay-title="Volume Down" { spawn "wpctl" "set-volume" "@DEFAULT_AUDIO_SINK@" "5%-"; }
            XF86AudioMute        hotkey-overlay-title="Mute Audio"  { spawn "wpctl" "set-mute" "@DEFAULT_AUDIO_SINK@" "toggle"; }
        }
      '';

      # Two layers, each doing one job, because neither writer does both.
      #
      # writePython3Bin compiles the source and runs flake8 AT BUILD TIME, so a syntax error
      # or an undefined name is a failed rebuild rather than a service that crash-loops after
      # activation. It also stamps the shebang with the interpreter from this flake's locked
      # nixpkgs, which a `/usr/bin/env python3` shebang would not. E501 is ignored because
      # flake8 wants 79 columns and this repo formats to nixfmt's 100.
      daemon = pkgs.writers.writePython3Bin "game-focus-daemon" {
        flakeIgnore = [ "E501" ];
      } (builtins.readFile ./game-focus.py);

      # writePython3Bin sets no PATH, and the daemon shells out to four tools it must not
      # resolve ambiently. This wrapper pins them, and shellcheck runs over it at build time.
      gameFocus = pkgs.writeShellApplication {
        name = "game-focus";
        runtimeInputs = [
          pkgs.niri # niri msg: the event stream and the inhibitor toggle
          pkgs.pipewire # pw-dump: playback streams and their owning pids
          pkgs.wireplumber # wpctl: the per-stream mute
          pkgs.systemd # systemctl --user: pausing the dictation units
        ];
        text = ''
          exec ${daemon}/bin/game-focus-daemon "$@"
        '';
      };

      args = lib.concatStringsSep " " (
        map (p: "--app-id-pattern ${lib.escapeShellArg p}") (cfg.appIdPatterns or [ ])
        ++ map (u: "--pause-unit ${lib.escapeShellArg u}") (cfg.pauseUnits or [ ])
        ++ [
          # The user-facing path, not the repo file: it is an out-of-store symlink to the
          # working tree (README.md §6.3), so reading through it always sees live edits.
          "--niri-config ${config.home.homeDirectory}/.config/niri/config.kdl"
          "--game-binds ${gameBinds}"
        ]
        ++ lib.optional (!(cfg.isolateFullscreen or true)) "--no-isolate-fullscreen"
      );
    in
    {
      config = lib.mkIf (cfg.enable or false) {
        systemd.user.services.game-focus = {
          Unit = {
            Description = "Scope game keyboard grab, audio, and dictation to focus (niri session)";
            PartOf = [ "graphical-session.target" ];
            # graphical-session.target is listed explicitly for the same reason as the
            # voxtype units (ai/voxtype/voxtype.nix): without it systemd infers the reverse
            # ordering and creates a cycle that drops a start job at login. voxtype.service
            # is ordered before this one because this one stops and starts it.
            After = [
              "graphical-session.target"
              "voxtype.service"
            ];
          };
          Install.WantedBy = [ "graphical-session.target" ];
          Service = {
            ExecStart = "${gameFocus}/bin/game-focus ${args}";
            Restart = "on-failure";
            RestartSec = 3;
            # Belt and braces on top of the daemon's own restore path: if it is killed in a
            # way that skips teardown, dictation still comes back. --no-block because this
            # also runs at logout, when the units it names are themselves stopping: waiting
            # on that job would deadlock the session teardown against itself.
            ExecStopPost = "${pkgs.systemd}/bin/systemctl --user --no-block start ${
              lib.concatStringsSep " " (cfg.pauseUnits or [ ])
            }";
          };
        };
      };
    };
}
