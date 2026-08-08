# niri user session, via Home Manager. The niri counterpart of kde/plasma-config.nix and
# gnome/gnome-dconf.nix: the per-user pieces of the niri desktop. Gated on the niri desktop,
# so it is inert under gnome/plasma. The osConfig reads use `or` defaults for the standalone
# Home Manager path (README.md §5.4, §6), same reason as the other session modules.
#
# Every long-lived piece runs as a systemd user service bound to graphical-session.target with
# Restart=on-failure, NOT as a niri spawn-at-startup. A service logs to the journal and
# self-heals, so a crash is visible and recovered. This matters because niri's empty backdrop
# is solid grey: when the shell died silently under spawn-at-startup, the result was an
# unrecoverable "grey screen" with no logs. Services plus the swaybg floor (concern 2) make
# that state impossible to reach. (Concern 5 is the one exception: a oneshot bound to
# noctalia-shell rather than a long-lived graphical-session service, since it sets the
# wallpaper once and exits.)
#
# Five concerns, all specific to running niri:
#   1. Noctalia, the session shell (bar, launcher, notifications, lock, OSD). Its own settings
#      are TOML the app rewrites live (GUI-managed, hot-reloaded), so they stay app-managed
#      (README.md §6.3); only the package and its service are declared here. The launcher/lock
#      keybinds drive it over Noctalia's IPC from config.kdl; if a bind does nothing, confirm
#      the IPC verbs against the running service with `noctalia-shell ipc show`.
#   2. swaybg paints my.desktop.wallpaper as a guaranteed background: the safety net. Even if
#      Noctalia is down, the screen shows the wallpaper, never bare grey. swaybg is only the
#      FLOOR, though: Noctalia draws its own wallpaper on top and hides it (concern 5 makes
#      them match). (Reuses the desktop-neutral my.desktop.wallpaper from
#      desktop/wallpaper/wallpaper.nix, the same image GNOME uses.)
#   3. The niri config (config.kdl), linked as an OUT-OF-STORE symlink straight to the repo
#      working-tree file so niri's hot-reload picks up edits with no rebuild (README.md §6.3,
#      mirroring ai/claude/claude-code.nix). Validate edits with `niri validate`.
#   4. A graphical polkit agent. programs.niri enables only the polkit framework, not an agent,
#      so privileged prompts (NetworkManager, removable-media mounts) would have nowhere to
#      appear. Run polkit-gnome as a user service bound to the graphical session.
#   5. Push my.desktop.wallpaper into Noctalia over IPC, so the one repo image drives both the
#      swaybg floor (concern 2) AND Noctalia's own wallpaper, instead of Noctalia showing its
#      packaged default (an owl) on top. Noctalia's wallpaper is app-managed runtime state, not
#      a file we own (README.md §6.3), so the reproducible path is to SET it on each login via
#      `noctalia-shell ipc call wallpaper set`. The repo wins on every login: change the
#      wallpaper by editing my.desktop.wallpaper, not Noctalia's UI (a UI change is reverted
#      next login). Bound to noctalia-shell so it re-pushes if the shell restarts.
#   6. Push my.desktop.niri.colorScheme into Noctalia over IPC, the colour-scheme analogue of
#      concern 5: pin a predefined scheme (dark variant) on each login instead of letting the
#      GUI-managed theme drift. Noctalia's theme is app-managed runtime state too, so the repo
#      wins by SETting generation method + scheme + dark mode every login. Unlike wallpaper there
#      is no IPC `get` to verify against, so it is best-effort: retry until the calls succeed
#      (the socket is ready), then exit. Change the theme by editing my.desktop.niri.colorScheme,
#      not Noctalia's UI. Also a oneshot bound to noctalia-shell, so it re-pushes on restart.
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
      # null in the standalone HM path (the stub osConfig carries only my.roles, README.md §6);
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

      # Pin Noctalia's colour scheme (concern 6). Sets the predefined generation method, the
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

          # 6. Sync Noctalia's colour scheme to my.desktop.niri.colorScheme (see header, concern 6).
          # Oneshot bound to noctalia-shell, same shape as the wallpaper sync below, so it runs once
          # the shell is up and re-runs whenever the shell restarts. Not gated on wallpaper.
          noctalia-colorscheme = {
            Unit = {
              Description = "Sync Noctalia colour scheme to my.desktop.niri.colorScheme (niri session)";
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
