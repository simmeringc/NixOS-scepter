# niri user session (HM): the per-user pieces of the niri desktop, counterpart to
# kde/plasma-config.nix and gnome/gnome-dconf.nix. Inert under gnome/plasma.
#
# Every long-lived piece runs as a systemd user service bound to graphical-session.target
# with Restart=on-failure, NEVER as a niri spawn-at-startup. niri's empty backdrop is solid
# grey, so a shell that dies under spawn-at-startup gives an unrecoverable grey screen with
# no logs. A service is visible in the journal and self-heals; the swaybg wallpaper floor
# below is the second half of that safety net.
#
# config.kdl is an out-of-store symlink to the working tree so niri hot-reloads edits with
# no rebuild. Validate with `niri validate`.
#
# Noctalia's own wallpaper and color scheme are app-managed runtime state, so the repo
# asserts them over IPC on every login. THE REPO WINS: change them via my.desktop.wallpaper
# and my.desktop.niri.colorScheme, because a change made in Noctalia's UI is reverted at the
# next login.
{
  flake.modules.homeManager.niri =
    {
      config,
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";
      # null in the standalone HM path (the stub osConfig carries only my.roles);
      # then the swaybg service is dropped, matching gnome-background.nix's null handling.
      wallpaper = osConfig.my.desktop.wallpaper or null;
      colorScheme = osConfig.my.desktop.niri.colorScheme or "Noctalia-default";

      # Push the configured wallpaper into Noctalia once its IPC answers (concern 5). Retries
      # because the noctalia-shell service being "started" (Type=simple) does not mean its IPC
      # socket is ready yet. Verifies with `get`, then exits 0; if Noctalia never comes up it
      # gives up quietly rather than failing the session, since swaybg (the floor) still shows
      # the same image. Only referenced when wallpaper != null, so the null path never forces
      # the string interpolation below.
      setNoctaliaWallpaper = pkgs.writeShellApplication {
        name = "noctalia-set-wallpaper";
        runtimeInputs = [
          pkgs.noctalia-shell
          pkgs.coreutils
        ];
        text = ''
          for _ in $(seq 1 30); do
            noctalia-shell ipc call wallpaper set "${toString wallpaper}" >/dev/null 2>&1 || true
            if [ "$(noctalia-shell ipc call wallpaper get 2>/dev/null)" = "${toString wallpaper}" ]; then
              exit 0
            fi
            sleep 1
          done
          exit 0
        '';
      };

      # Pin Noctalia's color scheme (concern 6). Sets the predefined generation method, the
      # scheme name, and the dark variant. Retries because, like the wallpaper push, the shell
      # being "started" does not mean its IPC socket answers yet; each call's exit status is the
      # readiness probe (there is no `get` to verify the scheme). Gives up quietly after 30s.
      setNoctaliaColorScheme = pkgs.writeShellApplication {
        name = "noctalia-set-colorscheme";
        runtimeInputs = [
          pkgs.noctalia-shell
          pkgs.coreutils
        ];
        text = ''
          for _ in $(seq 1 30); do
            if noctalia-shell ipc call colorScheme setGenerationMethod predefined >/dev/null 2>&1 \
              && noctalia-shell ipc call colorScheme set "${colorScheme}" >/dev/null 2>&1 \
              && noctalia-shell ipc call darkMode setDark >/dev/null 2>&1; then
              exit 0
            fi
            sleep 1
          done
          exit 0
        '';
      };

      # A user service that is part of the graphical session: start it once niri's session is
      # up, keep it running, and log to the journal. Shared by all three services below.
      graphicalService = description: execStart: {
        Unit = {
          Description = description; # capital D: systemd unit keys are case-sensitive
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
          After = [ "graphical-session.target" ];
        };
        Install.WantedBy = [ "graphical-session.target" ];
        Service = {
          ExecStart = execStart;
          Restart = "on-failure";
          RestartSec = 1;
        };
      };
    in
    {
      config = lib.mkIf onNiri {
        # Session shell + wallpaper tool. The terminal (ghostty) and wpctl (pipewire) come from
        # their own modules; noctalia-shell and swaybg are the niri-specific additions.
        # noctalia-shell must be on PATH too: the IPC keybinds in config.kdl spawn it by name.
        home.packages = [
          pkgs.noctalia-shell
          pkgs.swaybg
          # dotool: uinput-based keystroke/click injection, the no-API input-injection fallback
          # used by the niri-control skill (ai/claude/skills/niri-control), and a fallback in
          # Voxtype's output chain. It reads actions on stdin and types through /dev/uinput;
          # xdotool does not work under niri, and wtype only does since niri 26.04 added the
          # virtual-keyboard protocol, while dotool works everywhere including TTYs. It relies
          # on the uinput device + group that ai/voxtype/voxtype.nix enables, so it is only
          # functional while Voxtype is on (both are graphical-role, so always co-present
          # here). Previously supplied by the removed ai/handy.nix, then ai/openwhispr.nix.
          pkgs.dotool
        ];

        # Live-edited working-tree config; niri hot-reloads it. Assumes this repo is at ~/nixos.
        xdg.configFile."niri/config.kdl".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/config.kdl";

        systemd.user.services = {
          # 1. Session shell (see header, concern 1).
          noctalia-shell = graphicalService "Noctalia desktop shell (niri session)" "${pkgs.noctalia-shell}/bin/noctalia-shell";

          # 4. Graphical polkit authentication agent (see header, concern 4).
          polkit-gnome-authentication-agent-1 = graphicalService "polkit-gnome authentication agent" "${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1";

          # 6. Sync Noctalia's color scheme to my.desktop.niri.colorScheme (see header, concern 6).
          # Oneshot bound to noctalia-shell, same shape as the wallpaper sync below, so it runs once
          # the shell is up and re-runs whenever the shell restarts. Not gated on wallpaper.
          noctalia-colorscheme = {
            Unit = {
              Description = "Sync Noctalia color scheme to my.desktop.niri.colorScheme (niri session)";
              PartOf = [ "noctalia-shell.service" ];
              After = [ "noctalia-shell.service" ];
              Requires = [ "noctalia-shell.service" ];
            };
            Install.WantedBy = [ "noctalia-shell.service" ];
            Service = {
              Type = "oneshot";
              RemainAfterExit = true;
              ExecStart = "${setNoctaliaColorScheme}/bin/noctalia-set-colorscheme";
            };
          };
        }
        # 2. Wallpaper safety net (see header, concern 2). swaybg with no -o applies the image
        # to every output; --mode fill scales to cover. Dropped when no wallpaper is set.
        // lib.optionalAttrs (wallpaper != null) {
          swaybg = graphicalService "swaybg wallpaper (niri session)" "${pkgs.swaybg}/bin/swaybg --mode fill --image ${wallpaper}";

          # 5. Sync Noctalia's wallpaper to my.desktop.wallpaper (see header, concern 5). Oneshot,
          # ordered after the shell and bound to it (PartOf), so it runs once the shell is up and
          # re-runs whenever the shell restarts. RemainAfterExit keeps it "active" after success.
          noctalia-wallpaper = {
            Unit = {
              Description = "Sync Noctalia wallpaper to my.desktop.wallpaper (niri session)";
              PartOf = [ "noctalia-shell.service" ];
              After = [ "noctalia-shell.service" ];
              Requires = [ "noctalia-shell.service" ];
            };
            Install.WantedBy = [ "noctalia-shell.service" ];
            Service = {
              Type = "oneshot";
              RemainAfterExit = true;
              ExecStart = "${setNoctaliaWallpaper}/bin/noctalia-set-wallpaper";
            };
          };
        };
      };
    };
}
