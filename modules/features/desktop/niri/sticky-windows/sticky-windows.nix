# Sticky windows for niri: a matched window stays on the lane you are looking at.
#
# The want is the macOS picture-in-picture behaviour, where the video floats above the
# workspace on every Space instead of on the one that spawned it. Chrome gives the window
# (the title is the ONLY thing its player can be matched on: measured, it has no app-id at
# all); niri 26.04 gives no way to keep it with you, because it has no sticky/pinned window
# at all. Upstream is designing one (niri-wm/niri#932, where picture-in-picture is the
# maintainer's own second use case), and the open PR for it is conflicted and unreviewed, so
# it is not worth carrying as a patch next to the three niri patches this repo already
# maintains.
#
# THIS FOLLOWS FLOATING WINDOWS ONLY, so it depends on config.kdl's window rule floating the
# player. That rule was deleted on 2026-08-23 while chasing a resize regression and restored
# the same day, because deleting it also stopped the following (niri's own auto-float does
# not catch the player: no parent toplevel, not fixed height). The two are a pair; do not
# remove the rule without expecting this daemon to go quiet.
#
# SO THIS IS A STAND-IN WITH A DELETION DATE. When niri ships the rule, this whole
# directory goes and `open-sticky true` joins the window rule in config.kdl. Nothing else
# depends on it: the daemon holds no state, changes no configuration, and leaves every
# window where it is when it stops.
#
# Unlike fullscreen-focus/ next door this needs no wrapper: it talks to niri's socket
# directly with the standard library and shells out to nothing, so there is no PATH to
# pin. It has to use the socket rather than `niri msg` because only the socket can name a
# lane by ID; see the daemon's docstring for why an index would be actively wrong on
# this host.
#
# Cross-layer: options are nixos-class so the host declares them in one
# place, the service is homeManager-class because it is a per-session user daemon that
# needs NIRI_SOCKET. It needs no privileges at all beyond the session's own.
#
# See subsystems/window-management/window-behavior/2026-08-17_media-pip-across-workspaces.md.
{
  # ---- Options: host-facing, read by the Home Manager layer below via osConfig ----
  flake.modules.nixos.sticky-windows =
    { config, lib, ... }:
    {
      options.my.desktop.niri.stickyWindows = {
        enable = lib.mkEnableOption "keeping matched windows on the focused workspace";

        matches = lib.mkOption {
          # A submodule and not attrsOf, so that a misspelled key (`appId` for `app_id`)
          # fails the build. As a free-form attrset it evaluated fine, matched nothing, and
          # the daemon rejected it at startup once every RestartSec until systemd's start
          # limit gave up on the unit: a silent feature with a noisy journal.
          type = lib.types.listOf (
            lib.types.submodule {
              options = {
                app_id = lib.mkOption {
                  type = lib.types.nullOr lib.types.str;
                  default = null;
                  description = "Regex matched against the window's app-id, or null for any.";
                };
                title = lib.mkOption {
                  type = lib.types.nullOr lib.types.str;
                  default = null;
                  description = "Regex matched against the window's title, or null for any.";
                };
              };
            }
          );
          default = [
            {
              # Chrome's player, and it is title-only because it has to be: measured
              # on Chrome 151, whose picture-in-picture window reports an EMPTY app-id
              # (a native Wayland toplevel on which Chrome sets none — NOT an Xwayland
              # window, as this said until 2026-08-23), so there is nothing else to match
              # on. See the daemon's docstring. A second entry matching Firefox's
              # player went with the browser on 2026-08-23; see
              # subsystems/browsers/2026-08-23_chrome-only.md.
              title = "^Picture in picture$";
            }
          ];
          description = ''
            Windows to keep with you. Each entry takes `app_id`, `title`, or both, as
            regexes; an omitted half matches anything and both given halves must match.

            The default is Chrome's picture-in-picture player. The title is what identifies
            it, because that window carries no app-id at all, and it is a fixed string from
            the player's own markup rather than the video's name, so it does not change
            between videos or sites.

            THE DEFAULT IS AN ENGLISH STRING. Chrome titles the player in the UI language,
            so running it in another locale ends the match, and the symptom is not an
            error: the player simply opens tiled and stops following.

            A wrong pattern fails the same silent way, with the daemon running and nothing
            ever becoming sticky. Check a new case against `niri msg --json windows`.
          '';
        };

        sizes = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [
            "480x270"
            "640x360"
            "854x480"
            "1280x720"
          ];
          description = ''
            The size ladder `sticky-windows-resize` steps through, smallest first, as
            WIDTHxHEIGHT in logical pixels. The default is four 16:9 rungs.

            The next rung is chosen from the window's CURRENT width rather than a counter,
            so the ladder still behaves after you have dragged the player to some size of
            your own, and it wraps from the largest back to the smallest.

            A player may refuse: a client can hold a minimum size and niri will not force it
            below one, so the ladder is a request rather than a guarantee. (The reason
            recorded here until 2026-08-23 — "Chrome arrives through Xwayland with its own
            size hints" — was wrong. Chrome 151 is a native Wayland client on this machine.)
          '';
        };

        followTiled = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Follow a matched window even when it is not floating.

            Leave this false: with it false, taking the player out of the floating layout
            (Mod+Shift+Space) parks it where it is, and floating it again resumes the
            following. That is the only way to say "leave this one here", and it is held in
            the session's own state rather than in a flag the daemon would have to own,
            expose over some IPC of its own, and keep in sync.
          '';
        };

        parkOutputs = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ config.my.desktop.niri.parkingOutput ];
          description = ''
            Outputs whose workspaces are never followed onto.

            This is the desktops plugin's parking display (desktop/niri/niri-desktops/):
            inactive desktops' lanes live on an invisible forced connector, and
            activating one of those workspaces must never drag a sticky window onto
            an invisible screen. Belt and braces with the daemon's own rule that only
            focused activations count.
          '';
        };
      };

      # The submodule accepts an entry with neither half set, which would match every
      # window on the workspace and drag the lot around. Caught here rather than at runtime.
      config.assertions = lib.mkIf config.my.desktop.niri.stickyWindows.enable (
        map (m: {
          assertion = m.app_id != null || m.title != null;
          message = "my.desktop.niri.stickyWindows.matches has an entry with neither app_id nor title; that would match every window.";
        }) config.my.desktop.niri.stickyWindows.matches
      );
    };

  # ---- The daemon: one user service for the niri session ----
  flake.modules.homeManager.sticky-windows =
    {
      lib,
      pkgs,
      osConfig,
      ...
    }:
    let
      cfg = osConfig.my.desktop.niri.stickyWindows or { };

      # Every input and output of this daemon is niri IPC, so it has nothing to do on
      # another session. Gated the same way as the other niri features rather than left
      # to fail at runtime.
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      # writePython3Bin compiles the source and runs flake8 AT BUILD TIME, so a syntax
      # error or an undefined name is a failed rebuild rather than a service that
      # crash-loops after activation, and it stamps the shebang with this flake's locked
      # interpreter. E501 is ignored because flake8 wants 79 columns and this repo formats
      # to nixfmt's 100.
      daemon = pkgs.writers.writePython3Bin "sticky-windows" {
        flakeIgnore = [ "E501" ];
      } (builtins.readFile ./sticky-windows.py);

      # Only the halves that are set: a null would serialise as JSON null and the daemon
      # would compile it as a regex.
      matchArgs = lib.concatStringsSep " " (
        map (
          m: "--match ${lib.escapeShellArg (builtins.toJSON (lib.filterAttrs (_: v: v != null) m))}"
        ) (cfg.matches or [ ])
      );

      daemonArgs = lib.concatStringsSep " " (
        [ matchArgs ]
        ++ map (o: "--park-output ${lib.escapeShellArg o}") (cfg.parkOutputs or [ ])
        ++ lib.optional (cfg.followTiled or false) "--follow-tiled"
      );

      # The keybind's end of the same program. config.kdl can only spawn a name on PATH and
      # must not carry the match rules a second time (they would drift), so the patterns and
      # the ladder are baked in here and the bind passes only a direction.
      resize = pkgs.writeShellScriptBin "sticky-windows-resize" ''
        exec ${daemon}/bin/sticky-windows resize --step "''${1:-next}" ${matchArgs} ${
          lib.concatStringsSep " " (map (z: "--size ${lib.escapeShellArg z}") (cfg.sizes or [ ]))
        }
      '';
    in
    {
      config = lib.mkMerge [
        # Installed on any niri session, not gated on the follow feature. Resizing a player is
        # one IPC call and needs no daemon, so gating the binary on stickyWindows.enable would
        # only create a name that vanishes. config.kdl bound it to Hyper+P for a while; those
        # keys were removed on 2026-08-23 (a size ladder on the keyboard is a workaround for
        # dragging the player), so today this is a command you run by hand. If it is bound
        # again, keep the bind unconditional and this package unconditional together.
        (lib.mkIf onNiri { home.packages = [ resize ]; })

        (lib.mkIf (onNiri && (cfg.enable or false)) {
          systemd.user.services.sticky-windows = {
            Unit = {
              Description = "Keep matched windows on the focused lane";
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
              # Listed explicitly for the same reason as fullscreen-focus.service: without
              # it systemd infers the reverse ordering and creates a cycle that drops the
              # start job at login.
              After = [ "graphical-session.target" ];
            };
            Install.WantedBy = [ "graphical-session.target" ];
            Service = {
              ExecStart = "${daemon}/bin/sticky-windows daemon ${daemonArgs}";
              Restart = "on-failure";
              RestartSec = 3;
              # No ExecStopPost, deliberately. The daemon owns no state to restore: stopping
              # it leaves every window exactly where it stands.
            };
          };
        })
      ];
    };
}
