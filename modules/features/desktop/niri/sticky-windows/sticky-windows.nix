# Sticky windows for niri: a matched window stays on the workspace you are looking at.
#
# The want is the macOS picture-in-picture behaviour, where the video floats above the
# desktop on every Space instead of on the one that spawned it. Firefox already gives the
# window (config.kdl floats it by title); niri 26.04 gives no way to keep it with you,
# because it has no sticky/pinned window at all. Upstream is designing one
# (niri-wm/niri#932, where picture-in-picture is the maintainer's own second use case),
# and the open PR for it is conflicted and unreviewed, so it is not worth carrying as a
# patch next to the three niri patches this repo already maintains.
#
# SO THIS IS A STAND-IN WITH A DELETION DATE. When niri ships the rule, this whole
# directory goes and `open-sticky true` joins the window rule in config.kdl. Nothing else
# depends on it: the daemon holds no state, changes no configuration, and leaves every
# window where it is when it stops.
#
# Unlike fullscreen-focus/ next door this needs no wrapper: it talks to niri's socket
# directly with the standard library and shells out to nothing, so there is no PATH to
# pin. It has to use the socket rather than `niri msg` because only the socket can name a
# workspace by ID; see the daemon's docstring for why an index would be actively wrong on
# this host.
#
# Cross-layer (README.md §5.3): options are nixos-class so the host declares them in one
# place, the service is homeManager-class because it is a per-session user daemon that
# needs NIRI_SOCKET. It needs no privileges at all beyond the session's own.
#
# See subsystems/window-management/2026-08-17_media-pip-across-workspaces.md.
{
  # ---- Options: host-facing, read by the Home Manager layer below via osConfig ----
  flake.modules.nixos.sticky-windows =
    { lib, ... }:
    {
      options.my.desktop.niri.stickyWindows = {
        enable = lib.mkEnableOption "keeping matched windows on the focused workspace";

        matches = lib.mkOption {
          type = lib.types.listOf (lib.types.attrsOf lib.types.str);
          default = [
            {
              app_id = "^firefox$";
              title = "^Picture-in-Picture$";
            }
          ];
          description = ''
            Windows to keep with you. Each entry takes `app_id`, `title`, or both, as
            regexes; an omitted half matches anything and both given halves must match.

            The default is Firefox's picture-in-picture player. The title is what
            identifies it, since every Firefox window shares the app-id `firefox`, and it
            is a fixed string from the player's own markup rather than the video's name,
            so it does not change between videos or sites.

            A wrong pattern fails silently, with the daemon running and nothing ever
            becoming sticky. Check a new case against `niri msg --json windows`.
          '';
        };

        parkOutputs = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ "Virtual-1" ];
          description = ''
            Outputs whose workspaces are never followed onto.

            This is the desktops plugin's parking display (desktop/niri/niri-desktops/):
            inactive desktops' lanes live on a virtual connector that does not scan out,
            and activating one of those workspaces must never drag a sticky window onto
            an invisible screen. Belt and braces with the daemon's own rule that only
            focused activations count.
          '';
        };
      };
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
      daemon = pkgs.writers.writePython3Bin "sticky-windows-daemon" {
        flakeIgnore = [ "E501" ];
      } (builtins.readFile ./sticky-windows.py);

      args = lib.concatStringsSep " " (
        map (m: "--match ${lib.escapeShellArg (builtins.toJSON m)}") (cfg.matches or [ ])
        ++ map (o: "--park-output ${lib.escapeShellArg o}") (cfg.parkOutputs or [ ])
      );
    in
    {
      config = lib.mkIf (onNiri && (cfg.enable or false)) {
        systemd.user.services.sticky-windows = {
          Unit = {
            Description = "Keep matched windows on the focused niri workspace";
            PartOf = [ "graphical-session.target" ];
            # Listed explicitly for the same reason as fullscreen-focus.service: without
            # it systemd infers the reverse ordering and creates a cycle that drops the
            # start job at login.
            After = [ "graphical-session.target" ];
          };
          Install.WantedBy = [ "graphical-session.target" ];
          Service = {
            ExecStart = "${daemon}/bin/sticky-windows-daemon ${args}";
            Restart = "on-failure";
            RestartSec = 3;
            # No ExecStopPost, deliberately. The daemon owns no state to restore: stopping
            # it leaves every window exactly where it stands.
          };
        };
      };
    };
}
