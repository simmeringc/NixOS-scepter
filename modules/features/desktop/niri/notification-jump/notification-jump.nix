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
    { config, lib, ... }:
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

        clickToJump = lib.mkEnableOption ''
          routing a CLICK on a notification through the same resolver as the chord, so the
          card takes you to its sender across workspaces (patches noctalia-shell)
        '';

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

      # THE POINTER PATH. Upstream already tries to focus the sender when a card is clicked
      # and no default action takes it -- `focusSenderWindow(appName)` in
      # NotificationService.qml -- and it fails in the two ways this whole feature exists to
      # fix. It matches by app NAME, so it cannot separate seven Ghostty windows and takes
      # whichever the model lists first. And it focuses with a bare `focus-window --id`,
      # which CANNOT CROSS A WORKSPACE: the window sits on a lane parked on the invisible
      # output, the focus lands there, and the plugin's watchdog takes it straight back. So
      # clicking a card for anything on another desktop looks like the click did nothing --
      # which is exactly how it was reported.
      #
      # Both call sites route to notify-jump's `click` instead: same ladder, same
      # workspace-crossing focus through the desktops plugin, same anchor, so the escape
      # hatch brings you back from a click as it does from a press.
      #
      # THE JUMP MUST RUN EVEN WHEN THE NOTIFICATION HAS A DEFAULT ACTION, which is why the
      # `if (false)` is there rather than a plain call in the else branch. Upstream treats
      # focusing the sender as a FALLBACK for a card with no action to invoke, and that is
      # the wrong shape here: 42 of 42 Ghostty notifications on this machine carry a
      # `default` action, so every Claude-waiting-for-input card -- the exact case this
      # feature exists for -- took the action branch and never reached the jump. The action
      # is the app's business (Ghostty selects the right tab with it) and taking you there
      # is ours, and the app CANNOT do our half: a Wayland present() with no activation
      # token does not raise a window. So both run, the action first, our focus last.
      #
      # This is also a warning about how it was tested. `notify-send` attaches no actions,
      # so every probe took the else branch and passed while the real senders did not.
      # A probe that does not carry what the real thing carries proves nothing.
      #
      # KEYED ON THE NOTIFICATION ID, not on `model.timestamp`. Both call sites already hold
      # the internal id (they pass it to invokeAction on the line above), whereas `model` in
      # the history panel's nested MouseArea is a context property whose reachability is an
      # assumption rather than a fact. The service looks the id up in its own two models and
      # reads the timestamp there, which needs nothing to be in scope at the call site.
      #
      # The timestamp is what identifies WHICH notification, and that is the whole
      # difference from the chord: a click means this card, not the newest one.
      #
      # Spawned by BARE NAME from the session PATH, the same way the niri-desktops plugin
      # spawns notify-send, and it works for the same reason: notify-jump is in
      # home.packages, which is what puts it on that PATH (subsystems/notifications/).
      #
      # --replace-fail on all three: if a version bump moves either call site or renames
      # focusSenderWindow, the build stops rather than quietly restoring the behaviour that
      # made a click look broken.
      config = lib.mkIf config.my.desktop.niri.notificationJump.clickToJump {
        nixpkgs.overlays = [
          (_final: prev: {
            noctalia-shell = prev.noctalia-shell.overrideAttrs (old: {
              postPatch = (old.postPatch or "") + ''
                substituteInPlace Services/System/NotificationService.qml \
                  --replace-fail 'function focusSenderWindow(appName) {' ${lib.escapeShellArg ''
                    // Take the pointer to the sender the way the chord does: by the process
                      // that sent the notification, and through the workspaces plugin. See
                      // desktop/niri/notification-jump/ for why the function below cannot.
                      function jumpToSenderWindow(internalId) {
                        var stamp = 0;
                        var summary = "";
                        const models = [popupModel, historyModel];
                        for (var m = 0; m < models.length; m++) {
                          for (var i = 0; i < models[m].count; i++) {
                            const item = models[m].get(i);
                            if (item.id === internalId) {
                              stamp = (item.timestamp && item.timestamp.getTime) ? item.timestamp.getTime() : 0;
                              summary = item.summary || "";
                              m = models.length;
                              break;
                            }
                          }
                        }
                        Quickshell.execDetached(["notify-jump", "click", "--at", String(stamp), "--summary", String(summary)]);
                        return true;
                      }

                      function focusSenderWindow(appName) {''}

                substituteInPlace Modules/Notification/Notification.qml \
                  --replace-fail 'if (hasDefault && NotificationService.invokeActionAndSuppressClose(notificationId, "default")) {' \
                                 'if (hasDefault) NotificationService.invokeActionAndSuppressClose(notificationId, "default"); if (false) { // the jump below runs EITHER WAY -- desktop/niri/notification-jump/' \
                  --replace-fail 'NotificationService.focusSenderWindow(model.appName);' \
                                 'NotificationService.jumpToSenderWindow(notificationId);'

                substituteInPlace Modules/Panels/NotificationHistory/NotificationHistoryPanel.qml \
                  --replace-fail 'if (hasDefault && NotificationService.invokeAction(notificationDelegate.notificationId, "default")) {' \
                                 'if (hasDefault) NotificationService.invokeAction(notificationDelegate.notificationId, "default"); if (false) { // the jump below runs EITHER WAY -- desktop/niri/notification-jump/' \
                  --replace-fail 'NotificationService.focusSenderWindow(notificationDelegate.appName);' \
                                 'NotificationService.jumpToSenderWindow(notificationDelegate.notificationId);'
              '';
            });
          })
        ];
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
