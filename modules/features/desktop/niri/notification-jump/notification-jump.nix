# Notification jump: one chord takes you to the window that just notified you.
#
# The notification funnel (subsystems/notifications/) put every user-facing event in one
# place to be seen. This is the other half of that: acting on one. A card says something
# happened somewhere else, and until this the trip there was manual — read the card,
# work out the app, remember which workspace it lives on, switch, then pick the right
# window out of however many that app has open. Mod+Alt+Tab does the whole trip, and the
# same chord brings you home: press it again and you are back on the window you left, so
# answering a notification never costs you your place. Mod+Alt+Shift+Tab is the escape
# hatch for when notifications arrive faster than you answer them — it goes to the window
# the whole burst started from, unconditionally.
#
# TWO PARTS, AND THE SPLIT IS FORCED, not stylistic.
#
# `notification-source-recorder` watches the session bus and writes down which PROCESS
# sent each notification. It has to be a bus monitor rather than a noctalia-shell patch,
# and it has to run at notification time rather than at press time, and both of those are
# measured rather than assumed — see the script's header for the wire evidence. The short
# version: the sender is knowable only on the bus (Quickshell's Notification exposes
# `hints`, never the sender), Ghostty sends no `sender-pid` hint at all, and a
# notify-send that has already exited cannot have its parent looked up afterwards.
#
# `notify-jump` reads that file at press time, matches it against `niri msg -j windows`,
# and focuses through the desktops plugin. Everything about the resolution ladder,
# including why a pid beats an app-id and why an unresolvable record is skipped rather
# than reported, is in that script's header.
#
# WHY THE PID MATTERS AT ALL, since an app-id would be easier: this desktop runs seven
# Ghostty windows, and the notification that matters is "Claude is waiting for your
# input" from exactly one of them. An app-id ladder lands you on whichever Ghostty you
# used last, which is the one you were already looking at. 37 of the last 100
# notifications on this machine were that case. Each Ghostty window is its own process
# here, so the sender pid names the window, and the chord is precise instead of
# approximately right.
#
# ROLE-GATED, NOT HOST-FLIPPED, matching niri-focus-app.nix and niri-screencapture.nix:
# this is a feature of the niri desktop rather than a patch of somebody else's code, so
# there is nothing to roll back to and no upstream that a version bump can move under it.
# The two options below exist for the cases the ladder gets wrong, and both are inert
# empty by default.
#
# The recorder is a user service because it needs the session bus and nothing else; it
# holds no privilege and writes only to $XDG_RUNTIME_DIR, which is also where the record
# belongs on the merits — pids and window ids mean nothing across a session boundary, so
# the state SHOULD die at logout.
{
  # ---- Options: host-facing, read by the Home Manager layer below via osConfig ----
  flake.modules.nixos.notification-jump =
    { lib, ... }:
    {
      options.my.desktop.niri.notificationJump = {
        ignoreApps = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ ];
          example = [ "Steam" ];
          description = ''
            Notification senders the chord walks straight past, matched against the
            notification's app name AND its desktop-entry hint, case- and
            punctuation-insensitively (so "Trading View" and "TradingView" are one name).

            Mostly unnecessary, and deliberately empty by default. A notification whose
            sender owns no window cannot resolve to one, so it is skipped for free: this
            repo's own notify-send calls have niri or systemd for a parent, and neither
            owns a window. Reach for this only when a sender that DOES own a window is
            one you never want to be taken to.
          '';
        };

        appIdMap = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = { };
          example = {
            "Fastmail" = "brave-app.fastmail.com__-Default";
          };
          description = ''
            Pin a notification sender to an exact window app-id, overriding every
            heuristic. The name is matched the same way as ignoreApps; the value is an
            app-id compared case-insensitively, as in focus-app.

            An override that names an app-id nothing is running is a MISS, not a
            fall-through to the guesses: it was written because one of them was wrong.
          '';
        };
      };
    };

  # ---- The recorder, the CLI, and the chord's end of the wire ----
  flake.modules.homeManager.notification-jump =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";
      cfg = osConfig.my.desktop.niri.notificationJump or { };

      sourcesName = "niri-notification-sources.json";
      walkName = "niri-notification-jump.state";

      # $XDG_RUNTIME_DIR is set for the user service and for anything niri spawns, but
      # the fallback keeps a hand-run `notify-jump state` honest from any shell.
      runtimeDir = ''runtime="''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"'';

      recorder = pkgs.writers.writePython3Bin "notification-source-recorder-daemon" {
        flakeIgnore = [ "E501" ];
      } (builtins.readFile ./notification-source-recorder.py);

      resolver = pkgs.writers.writePython3Bin "notify-jump-resolver" {
        flakeIgnore = [ "E501" ];
      } (builtins.readFile ./notify-jump.py);

      # writePython3Bin sets no PATH and both scripts shell out, so each gets a wrapper
      # that pins its tools; shellcheck runs over these at build time.
      recorderBin = pkgs.writeShellApplication {
        name = "notification-source-recorder";
        runtimeInputs = [
          pkgs.systemd # busctl: the bus monitor, and the sender-pid lookup
          pkgs.coreutils # id, for the runtime-dir fallback
        ];
        text = ''
          ${runtimeDir}
          exec ${recorder}/bin/notification-source-recorder-daemon --out "$runtime/${sourcesName}" "$@"
        '';
      };

      jumpArgs = lib.concatStringsSep " " (
        map (a: "--ignore-app ${lib.escapeShellArg a}") (cfg.ignoreApps or [ ])
        ++ lib.mapAttrsToList (
          name: appId: "--map ${lib.escapeShellArg "${name}=${appId}"}"
        ) (cfg.appIdMap or { })
      );

      notifyJump = pkgs.writeShellApplication {
        name = "notify-jump";
        runtimeInputs = [
          pkgs.niri # niri msg: the window list, and the fallback focus
          pkgs.noctalia-shell # ipc call: the workspace-crossing focus
          pkgs.libnotify # notify-send: the "nothing to jump to" notice
          pkgs.coreutils
        ];
        text = ''
          ${runtimeDir}
          exec ${resolver}/bin/notify-jump-resolver \
            --sources "$runtime/${sourcesName}" \
            --state "$runtime/${walkName}" \
            ${jumpArgs} "$@"
        '';
      };
    in
    {
      config = lib.mkIf (osConfig.my.roles.graphical && onNiri) {
        home.packages = [ notifyJump ];

        systemd.user.services.notification-source-recorder = {
          Unit = {
            Description = "Record which process sent each notification";
            PartOf = [ "graphical-session.target" ];
            # Listed explicitly for the same reason as the voxtype and fullscreen-focus
            # units: without it systemd infers the reverse ordering and creates a cycle
            # that drops the start job at login.
            After = [ "graphical-session.target" ];
            # The bus can be restarted and busctl can be killed; every second this is
            # down is a second of notifications with no recorded sender, and the chord
            # degrades silently to the app-id ladder rather than erroring.
            StartLimitIntervalSec = 0;
          };
          Install.WantedBy = [ "graphical-session.target" ];
          Service = {
            ExecStart = "${recorderBin}/bin/notification-source-recorder";
            Restart = "always";
            RestartSec = 2;
          };
        };
      };
    };
}
