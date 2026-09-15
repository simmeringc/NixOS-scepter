# Fullscreen focus: while a fullscreen window is focused, the workspace gets out of its way.
# Its keybinds stop firing, dictation stops listening for a key the app needs, and the app
# goes silent the moment you look at something else. Leaving is always deliberate.
#
# Fullscreen is the trigger because it is the honest signal for "I am immersed in this", and
# it needs no list to maintain: a game, a video, an emulator, a VM all qualify. Steam's
# app-ids are matched too, for a game that runs windowed.
#
# Three things steal keys from a fullscreen app on this machine, on two layers, and only one
# of them is reachable from the compositor:
#
#   - niri's own binds. Suppressed by swapping niri onto a cut-down config. niri's keyboard
#     shortcut inhibitor cannot do this job: it is client-initiated, and xwayland-satellite
#     (which runs every Proton game here) never requests it, so an X11 app can never take
#     the grab on its own. Swapping the config needs no cooperation from the app at all.
#   - voxtype's push-to-talk and its middle-mouse trigger (ai/voxtype/). These read evdev
#     directly, BELOW the Wayland session, so nothing in the compositor touches them, and
#     the two are treated DIFFERENTLY. Keyboard PTT keeps running: it is
#     RIGHT Ctrl, a key no game binds and nothing else on the machine emits
#     (input/mac-keys.nix keeps every synthetic Ctrl on the left), so dictation inside a
#     game is simply safe. That retired a second voxtype daemon triggered by Hyper+Space,
#     which existed only because the old PTT key was Left Ctrl, i.e. crouch. The WATCHER
#     triggers (middle mouse, Ctrl+Grave; ai/voxtype/ptt-watcher.py) are still stopped
#     (pauseUnits): a button has no left and right side to separate, its 0.5s hold has
#     no movement-cancel, and the unconsumed chord would reach the game, so a melee bind
#     or a drag would dictate into it.
#   - xremap's Caps->Hyper and Alt+arrow rewrites (input/mac-keys.nix), also evdev. Left
#     alone deliberately, and what that buys is the Hyper layer: Caps asserts the four
#     modifiers inside a sealed app, and the cut-down set below listens for them, so
#     Hyper+D and the whole Hyper+1..6 capture ladder fire while sealed in. It also
#     protects the layer below, where Alt+arrow keeps editing text the mac way in a game's
#     own chat box.
#
# There is no "fullscreen mode" flag to get out of sync: the workspace's own state (which
# window is in front, is it fullscreen, is the overview open) IS the state, so any number of
# fullscreen windows needs no special casing. In front is not the same as holding the
# keyboard, which is what fullscreen-focus.py's effective_focus exists to sort out.
#
# See fullscreen-focus.py for the mechanism and subsystems/window-management/window-behavior/2026-08-13_gaming-keybind-isolation.md for
# the evidence behind the design.
#
# Cross-layer: the options are nixos-class so the host sets them in one
# place, the daemon is homeManager-class because it is a per-session user service that needs
# NIRI_SOCKET and drives `systemctl --user`. It needs no privileges beyond the session's own.
{
  # ---- Options: host-facing, read by the Home Manager layer below via osConfig ----
  flake.modules.nixos.fullscreen-focus =
    { lib, ... }:
    {
      options.my.desktop.niri.fullscreenFocus = {
        enable = lib.mkEnableOption "scoping niri's binds, audio, and dictation to a focused fullscreen window";

        isolateFullscreen = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Treat ANY fullscreen window as something to seal off, not just the app-ids below.

            niri's IPC has no is_fullscreen field, so this is inferred from geometry: a
            window is fullscreen when it is exactly its output's logical size. A merely
            maximized window never matches, because layout gaps and the shell's exclusive
            zones always take a few pixels off. The comparison is per output, since the
            desktops plugin parks workspaces on DP-1 at a different logical size.

            The trade-off worth knowing: a fullscreen video counts too, so its audio mutes
            when you tab away and its binds drop to the fullscreen set while it is focused.
            Set false to match app-ids only. (Dictation deliberately does not change
            key here; see resumeUnits.)
          '';
        };

        appIdPatterns = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [
            # A Proton game's WM_CLASS through xwayland-satellite, e.g. steam_app_4986460.
            # Mostly redundant now that fullscreen is the trigger; it covers a windowed game.
            "^steam_app_"
          ];
          description = ''
            Regexes matched against a window's app-id, sealed off whether fullscreen or not.
            A wrong pattern fails silently, with the daemon running and simply never
            matching, so check new cases against `niri msg --json windows`.
          '';
        };

        exemptStreamPatterns = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [
            # Discord's playback node, i.e. other people's voices. Its own name, not the
            # app's: Discord publishes application.name as "WEBRTC VoiceEngine" and nothing
            # else on this machine uses it. Its capture node shares the name and is never
            # a candidate anyway, since only Stream/Output/Audio is ever considered.
            "^WEBRTC VoiceEngine$"
          ];
          description = ''
            Regexes matched against a playback stream's PipeWire application.name (and
            media.name), never muted no matter what is fullscreen in front of them.

            This is the voice-chat carve-out. The audio rule mutes everything that is not
            the focused fullscreen window, and it attributes streams to windows, so a voice
            client loses its audio the moment a game takes the screen: its window is by
            definition not the one in front. Matching the stream is the only level where
            that is fixable.

            Scope this as narrowly as the stream allows. A pattern broad enough to catch a
            second game or a browser tab quietly gives back the isolation the daemon exists
            to provide.
          '';
        };

        resumeUnits = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          description = ''
            systemd user units run ONLY while a fullscreen window is focused, stopped
            otherwise. The mirror of pauseUnits, swapped in the same step so the two never
            overlap.

            EMPTY, deliberately. A second fullscreen-only dictation daemon is the design
            ai/voxtype/ rejects: PTT is Right Ctrl, which no game binds, so there is
            nothing to resume in a game. pauseUnits is still non-empty, so the swap step
            itself is very much alive.
          '';
        };

        pauseUnits = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ "voxtype-ptt-watcher.service" ];
          description = ''
            systemd user units stopped while a fullscreen window is focused: the evdev-level
            grabbers no compositor mechanism can suppress. Restored on daemon exit, including
            a crash, so nothing they provide can stay dead.

            voxtype.service is deliberately NOT in this list: its trigger is Right
            Ctrl, which no game binds, so keyboard dictation keeps working inside a game.

            The watcher triggers ARE here, and the difference is the whole reason this
            option still has a default. ai/voxtype/ptt-watcher.py watches read-only: its
            middle-mouse trigger is a 0.5s hold with no movement-cancel, so a melee bind
            held a beat too long, or any middle-drag, would start dictation, duck the game's
            audio and type the transcript into it (a mouse button cannot be given a side the
            way Ctrl can), and its Ctrl+Grave chords are not consumed while sealed in (the
            swallow binds live in config.kdl, which is exactly what this daemon strips), so
            the game would see them while dictation ran.
          '';
        };
      };
    };

  # ---- The watcher itself: one user service for the niri session ----
  flake.modules.homeManager.fullscreen-focus =
    {
      config,
      lib,
      pkgs,
      osConfig,
      ...
    }:
    let
      cfg = osConfig.my.desktop.niri.fullscreenFocus or { };

      # Every input and output of this daemon is niri IPC, so it has nothing to do on
      # another session. Gated the same way as the other niri features (noctalia-dock.nix,
      # niri-clipboard.nix) rather than left to fail at runtime.
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      # The ONLY binds niri keeps while a fullscreen window is focused. Everything else in
      # config.kdl is dropped, so Mod+Q cannot close the app and Mod+arrows cannot tile it.
      #
      # EVERY BIND HERE CARRIES allow-inhibiting=false, and that is the precedence guarantee:
      # niri always handles these itself and never passes them to the window, even when the
      # app has asked niri to stop processing shortcuts (a VM, an RDP client, gamescope).
      # Without it, a well-behaved app that takes the grab would swallow the exits and leave
      # the session with no way out. These keys must be the one thing an app cannot take.
      fullscreenBinds = pkgs.writeText "niri-fullscreen-binds.kdl" ''
        binds {
            // #"Fullscreen"

            // TWO WAYS OUT, and there must always be at least two, because niri can consider
            // a window fullscreen while the app's own UI does not. An exit that depends on
            // the app agreeing is not an exit.
            //
            // Mod+Shift+F toggles fullscreen, exactly as it does on the normal desktop. It
            // is a plain toggle on purpose: an earlier version second-guessed the result and
            // fell back to the overview, and the fallback raced niri's own animation, so
            // pressing the key sometimes landed in the overview instead of just toggling.
            // Fullscreen must fullscreen. The overview is its own key, not a side effect.
            //
            // HYPER+D opens the overview, which never touches the window and always works;
            // it is the exit of last resort when an app re-asserts its own fullscreen.
            //
            // MOD+D is bound to the same action, added 2026-08-23, so the desktop chord
            // keeps working inside a sealed app. The overview is Mod+D everywhere else,
            // and having it go dead in the one place you most want a way out was the
            // complaint. Hyper+D stays: the two are not interchangeable, and this set's
            // rule is that there are always at least two ways out.
            //
            // The trade-off, which is why Mod+D was left unbound until now: D is
            // strafe-right in every shooter, Mod is one key from it, and sealed in, a
            // bind that fires by accident throws you out of the game. Before this the
            // chord passed through to the app; now a brushed Super mid-firefight lands
            // you in the overview. Hyper cannot misfire that way — it is Caps expanded
            // by xremap's modmap (input/mac-keys.nix) into Ctrl+Alt+Shift+Super, four
            // modifiers no game binds and nothing presses by mistake. If the misfire
            // shows up in play, delete the Mod+D line; Hyper+D is unaffected.
            Mod+Shift+F           allow-inhibiting=false hotkey-overlay-title="Exit Fullscreen" { fullscreen-window; }
            Mod+Ctrl+Alt+Shift+D  allow-inhibiting=false hotkey-overlay-title="Overview [Hyper+D]" { toggle-overview; }
            Mod+D                 allow-inhibiting=false hotkey-overlay-title="Overview [Mod+D]" { toggle-overview; }

            // Dictation needs NO BIND HERE, and that is the point. It is hold-to-talk on
            // RIGHT Ctrl, read straight off evdev by voxtype's own listener, which is below
            // every compositor mechanism and therefore works identically sealed in or out.
            // No Hyper+Space no-op bind here: that swallow only matters for a trigger
            // involving Space, and no trigger does. See ai/voxtype/.

            XF86AudioRaiseVolume allow-inhibiting=false hotkey-overlay-title="Volume Up"   { spawn "wpctl" "set-volume" "@DEFAULT_AUDIO_SINK@" "5%+"; }
            XF86AudioLowerVolume allow-inhibiting=false hotkey-overlay-title="Volume Down" { spawn "wpctl" "set-volume" "@DEFAULT_AUDIO_SINK@" "5%-"; }
            XF86AudioMute        allow-inhibiting=false hotkey-overlay-title="Mute Audio"  { spawn "wpctl" "set-mute" "@DEFAULT_AUDIO_SINK@" "toggle"; }

            // #"Screenshots & Capture"

            // The full Hyper capture ladder from config.kdl, carried into the fullscreen set
            // unchanged. Capturing a game or a video is the case you most want it for, and
            // before this the whole ladder went dead exactly there: the chords fell through
            // to the app, which is neither a capture nor a no-op.
            //
            // These are safe in a set that is otherwise kept small, and the two reasons are
            // separate. Hyper is Caps expanded to Ctrl+Alt+Shift+Super
            // (input/mac-keys.nix), which no game binds and nothing presses by accident, so
            // they cost the app no keys. And every one is a bare `spawn`: unlike the desktop
            // binds this set exists to strip, none of them touches the window's state, so a
            // stray press costs a notification, never the game. That is the line for adding
            // anything else here.
            //
            // allow-inhibiting=false is REQUIRED here and is the one difference from the
            // config.kdl copies, which carry the flag's default. Sealed in, a client holding
            // a shortcut grab (a VM, gamescope, an RDP viewer) would otherwise take the
            // whole ladder back, and a bind set that stops working inside a grab is no
            // better than not having it.
            //
            // The capture tools are desktop/niri/niri-screencapture.nix, and the two
            // surfaces they open are treated differently, correctly and for one reason.
            // SLURP, the region picker every one of these opens first, is a layer surface:
            // it takes the keyboard without taking the window, so the seal holds and the
            // game keeps its audio while you drag out a region (effective_focus in
            // fullscreen-focus.py). SATTY is a real window, so opening the editor is
            // leaving, and the desktop bind set comes back for as long as it is up.
            Mod+Ctrl+Alt+Shift+1 allow-inhibiting=false hotkey-overlay-title="Screenshot: region to clipboard [Hyper+1]" { spawn "shot-region-copy"; }
            Mod+Ctrl+Alt+Shift+2 allow-inhibiting=false hotkey-overlay-title="Screenshot: region to editor, saves no clipboard [Hyper+2]" { spawn "shot-region-edit"; }
            Mod+Ctrl+Alt+Shift+3 allow-inhibiting=false hotkey-overlay-title="OCR region to clipboard [Hyper+3]" { spawn "shot-ocr"; }
            Mod+Ctrl+Alt+Shift+4 allow-inhibiting=false hotkey-overlay-title="Screenshot: pick window to editor [Hyper+4]" { spawn "shot-window-edit"; }
            Mod+Ctrl+Alt+Shift+5 allow-inhibiting=false hotkey-overlay-title="Screenshot: whole screen to editor, saves no clipboard [Hyper+5]" { spawn "shot-screen-edit"; }
            Mod+Ctrl+Alt+Shift+6 allow-inhibiting=false hotkey-overlay-title="Screen recording: start/stop [Hyper+6]" { spawn "screenrec-toggle"; }
        }
      '';

      # Two layers, each doing one job, because neither writer does both.
      #
      # writePython3Bin compiles the source and runs flake8 AT BUILD TIME, so a syntax error
      # or an undefined name is a failed rebuild rather than a service that crash-loops after
      # activation. It also stamps the shebang with the interpreter from this flake's locked
      # nixpkgs, which a `/usr/bin/env python3` shebang would not. E501 is ignored because
      # flake8 wants 79 columns and this repo formats to nixfmt's 100.
      daemon = pkgs.writers.writePython3Bin "fullscreen-focus-daemon" {
        flakeIgnore = [ "E501" ];
      } (builtins.readFile ./fullscreen-focus.py);

      # writePython3Bin sets no PATH, and the daemon shells out to four tools it must not
      # resolve ambiently. This wrapper pins them, and shellcheck runs over it at build time.
      fullscreenFocus = pkgs.writeShellApplication {
        name = "fullscreen-focus";
        runtimeInputs = [
          pkgs.niri # niri msg: the event stream, config loading, validation
          pkgs.pipewire # pw-dump: playback streams and their owning pids
          pkgs.wireplumber # wpctl: the per-stream mute
          pkgs.systemd # systemctl --user: swapping the dictation daemons
        ];
        text = ''
          exec ${daemon}/bin/fullscreen-focus-daemon "$@"
        '';
      };

      # The user-facing path, not the repo file: it is an out-of-store symlink to the
      # working tree, so reading through it always sees live edits.
      niriConfig = "${config.home.homeDirectory}/.config/niri/config.kdl";

      args = lib.concatStringsSep " " (
        map (p: "--app-id-pattern ${lib.escapeShellArg p}") (cfg.appIdPatterns or [ ])
        ++ map (p: "--exempt-stream-pattern ${lib.escapeShellArg p}") (cfg.exemptStreamPatterns or [ ])
        ++ map (u: "--pause-unit ${lib.escapeShellArg u}") (cfg.pauseUnits or [ ])
        ++ map (u: "--resume-unit ${lib.escapeShellArg u}") (cfg.resumeUnits or [ ])
        ++ [
          "--niri-config ${niriConfig}"
          "--fullscreen-binds ${fullscreenBinds}"
        ]
        ++ lib.optional (!(cfg.isolateFullscreen or true)) "--no-isolate-fullscreen"
      );
    in
    {
      config = lib.mkIf (onNiri && (cfg.enable or false)) {
        systemd.user.services.fullscreen-focus = {
          Unit = {
            Description = "Scope niri binds, audio, and dictation to a focused fullscreen window";
            PartOf = [ "graphical-session.target" ];
            # graphical-session.target is reached by EVERY desktop, not just this one, so a
            # unit wanted by it starts under any of them. niri is the only desktop installed
            # as of 2026-08-27, which makes this defensive rather than load-bearing today --
            # it stopped being load-bearing when Plasma was removed, and it earned its place
            # while Plasma was here: the whole niri stack came up over Plasma's panel.
            # Kept because the failure it prevents is silent and the cost is one line.
            ConditionEnvironment = "XDG_CURRENT_DESKTOP=niri";
            # Belt and braces, because the condition alone is not sound: it reads the
            # systemd USER MANAGER environment, and that manager outlives the session. If a
            # different desktop fails to overwrite XDG_CURRENT_DESKTOP the stale "niri" is
            # still there and the condition passes. Requisite checks live state instead --
            # it fails the unit when niri.service is not ALREADY active and, unlike
            # Requires, never starts it. niri.service is Before=graphical-session.target, so
            # it is always active by the time these run in a real niri session.
            Requisite = [ "niri.service" ];
            # graphical-session.target is listed explicitly for the same reason as the
            # voxtype units (ai/voxtype/voxtype.nix): without it systemd infers the reverse
            # ordering and creates a cycle that drops a start job at login. voxtype.service
            # is ordered before this one because this one stops and starts it.
            After = [
              "graphical-session.target"
              "voxtype.service"
            ];
            # NEVER GIVE UP RESTARTING. systemd's default is to stop trying after 5 failures
            # in 10s, and every second this is not running is a second the workspace's binds
            # are live under a fullscreen game, silently and for the rest of the session.
            # A daemon whose whole job is to keep the keys away from a game is one that has
            # to come back every time; the failure it is protecting against is precisely a
            # repeated one.
            StartLimitIntervalSec = 0;
          };
          Install.WantedBy = [ "graphical-session.target" ];
          Service = {
            ExecStart = "${fullscreenFocus}/bin/fullscreen-focus ${args}";
            Restart = "on-failure";
            # The gap here is UNSEALED TIME: exiting restores the workspace config (see
            # ExecStopPost) so a crash cannot lock the session, and the replacement reseals
            # about a second after it starts. 3s was long enough to notice mid-game.
            RestartSec = 1;
            # Belt and braces on top of the daemon's own restore path, for a SIGKILL that
            # skips teardown entirely. Restoring the config is the important one: without
            # it a hard kill during fullscreen leaves niri on the cut-down bind set with
            # nothing left running to switch it back, which is a locked session.
            #
            # Every entry is `-` prefixed so one failure cannot block the rest, and the
            # systemctl calls are --no-block because this also runs at logout, when the
            # units named are themselves stopping and waiting would deadlock teardown.
            # The two systemctl lines are emitted only when their lists are non-empty:
            # `systemctl stop` with no unit names is a usage error, and both lists default
            # to empty now that dictation runs unswapped.
            ExecStopPost = [
              "-${pkgs.niri}/bin/niri msg action load-config-file --path ${niriConfig}"
            ]
            ++ lib.optional (cfg.resumeUnits or [ ] != [ ])
              "-${pkgs.systemd}/bin/systemctl --user --no-block stop ${
                lib.concatStringsSep " " cfg.resumeUnits
              }"
            ++ lib.optional (cfg.pauseUnits or [ ] != [ ])
              "-${pkgs.systemd}/bin/systemctl --user --no-block start ${
                lib.concatStringsSep " " cfg.pauseUnits
              }";
          };
        };
      };
    };
}
