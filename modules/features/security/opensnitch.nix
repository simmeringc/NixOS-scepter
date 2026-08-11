# OpenSnitch: application-level outbound firewall (endpoint security plan Part 1,
# Layer 3 / Phase 3). The LuLu equivalent: it attributes outbound connections to the
# process that made them and can prompt/allow/deny per app. Here it runs as VISIBILITY,
# not enforcement (Layer 3 principle): Linux has no app identity, so an allowed binary
# is an open proxy; the value is seeing the surprise phone-home, not building a boundary.
# Cross-layer per README.md §5.3: the daemon is system, the UI is a user service.
#
# Fail-OPEN on purpose (DefaultAction = allow), with one load-bearing subtlety: while a
# GUI is connected the daemon ADOPTS THE GUI'S default action, so the value set below
# only holds while no window is open. The opensnitch-gui wrapper in the Home Manager
# half pins the GUI to allow for exactly this reason. Without it, opening the window
# turns this host fail-closed and prompts nobody answers become real blocks.
#
# UI behaviour is `my.security.opensnitch.mode`, which controls ONE thing: whether the
# tray UI autostarts at login. It does not change daemon behaviour. Any connected GUI
# makes the daemon interactive, so "log-only" means "no window unless you open one",
# not "no prompts".
#
# ProcMonitorMethod = proc, deliberately: the eBPF backend the research preferred needs
# a kernel-matched probe module, which cannot be verified unattended; a mismatch makes
# the daemon fail to start. proc has no kernel-module dependency and reliably attributes
# most connections. Switch to "ebpf" as a live tune-up once confirmed loading on this
# kernel (a one-line change here).
{
  flake.modules.nixos.opensnitch =
    { config, lib, ... }:
    let
      cfg = config.my.security.opensnitch;
    in
    {
      options.my.security.opensnitch = {
        enable = lib.mkEnableOption "OpenSnitch application firewall (visibility mode, fail-open)";
        mode = lib.mkOption {
          type = lib.types.enum [
            "prompt"
            "log-only"
          ];
          default = "prompt";
          description = ''
            UI behaviour. "prompt" autostarts the tray UI at login, so unmatched
            connections ask (LuLu-style). "log-only" does not autostart it: nothing
            appears unless you launch `opensnitch-gui` yourself. Autostart is all this
            controls. The daemon turns interactive whenever a GUI connects, in either
            mode, which is why the wrapper pins the GUI's default action to allow.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        services.opensnitch = {
          enable = true;
          settings = {
            DefaultAction = "allow"; # fail-open; a connected GUI overrides this (see header)
            DefaultDuration = "until restart"; # session-scoped decisions while soaking
            ProcMonitorMethod = "proc"; # no kernel-module dependency (see header); ebpf is the tune-up
            Firewall = "iptables"; # match the system firewall backend (networking.firewall)
          };
          rules = {
            # Allow all loopback traffic silently, so internal services (immich talking to
            # itself on ::1, dev servers on 127.0.0.1, backrest on localhost, ...) never
            # trigger a prompt. This is what makes it behave like LuLu did on macOS, which
            # prompts on outbound INTERNET, not on localhost. precedence so it wins before
            # any prompt fires. Matches IPv4 loopback (127/8), ::1, and v4-mapped loopback.
            "000-allow-loopback" = {
              name = "000-allow-loopback";
              enabled = true;
              action = "allow";
              duration = "always";
              precedence = true;
              operator = {
                type = "regexp";
                sensitive = false;
                operand = "dest.ip";
                data = "^(127\\.[0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3}|::1|::ffff:127\\.[0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3})$";
              };
            };
          };
          # Remaining prompts are for real outbound INTERNET connections from apps with no
          # rule yet: the LuLu experience. Allow each app once and they go quiet. Add more
          # declared rules here (e.g. an early allow for the browser's QUIC/UDP to dodge the
          # interception throughput ceiling) as the event log shows the real traffic.
        };
      };
    };

  flake.modules.homeManager.opensnitch =
    {
      osConfig,
      pkgs,
      lib,
      ...
    }:
    let
      enabled = (osConfig.my.security.opensnitch.enable or false) && osConfig.my.roles.graphical;
      autostart = (osConfig.my.security.opensnitch.mode or "prompt") == "prompt";

      # Every launch of the GUI goes through this, because launching the GUI is what makes
      # the daemon interactive. It pins the one setting that must not drift and works
      # around two display quirks that are individually survivable and jointly not.
      opensnitch-gui = pkgs.writeShellApplication {
        name = "opensnitch-gui";
        runtimeInputs = with pkgs; [
          opensnitch-ui
          coreutils
          findutils
          gawk
          jq
        ];
        text = ''
          # A connected GUI overwrites the daemon's DefaultAction with its own setting
          # (opensnitch service.py, _overwrite_nodes_config). A GUI defaulting to deny
          # therefore turns the fail-open daemon fail-closed for as long as the window is
          # open, and prompts that time out unanswered become blocks. Pin the GUI to allow
          # (ACTION_ALLOW_IDX = 1). Only this key is pinned: the rest of settings.conf is
          # app-managed state (window geometry, column widths), so rewrite in place rather
          # than owning the file (README.md §6.3).
          conf="''${XDG_CONFIG_HOME:-$HOME/.config}/opensnitch/settings.conf"
          mkdir -p "$(dirname "$conf")"
          [ -e "$conf" ] || : > "$conf"
          awk '
            /^\[global\][[:space:]]*$/ { print; print "default_action=1"; insec = 1; seen = 1; next }
            /^\[/                                   { insec = 0; print; next }
            insec && /^default_action[[:space:]]*=/ { next }
                                                    { print }
            END { if (!seen) { print "[global]"; print "default_action=1" } }
          ' "$conf" > "$conf.tmp" && mv "$conf.tmp" "$conf"

          # Qt renders at native pixels under xwayland-satellite, so on a scaled output
          # every widget lands at 1/scale. Take the scale from niri. Virtual-* is skipped
          # deliberately: the vkms parking output is not a real display and its scale of
          # 1.0 would win the comparison and shrink the UI again.
          if [ -z "''${NIRI_SOCKET:-}" ]; then
            NIRI_SOCKET=$(find "/run/user/$(id -u)" -maxdepth 1 -name 'niri.*.sock' -print -quit 2>/dev/null || true)
            export NIRI_SOCKET
          fi
          scale=1
          if [ -n "''${NIRI_SOCKET:-}" ] && command -v niri >/dev/null 2>&1; then
            scale=$(niri msg -j outputs 2>/dev/null | jq -r '
              [ .[]
                | select((.name | startswith("Virtual-")) | not)
                | select(.logical != null)
                | .logical.scale
              ] | max // 1' 2>/dev/null || echo 1)
          fi
          export QT_SCALE_FACTOR="''${scale:-1}"

          # The prompt dialog positions itself from QCursor.pos(), which Wayland does not
          # report to clients: it resolves to no screen and the resulting AttributeError
          # takes the whole GUI down on the first prompt. XWayland reports a real cursor,
          # so run under xcb (xwayland-satellite provides it, desktop/niri/niri-xwayland.nix).
          export QT_QPA_PLATFORM=xcb

          exec opensnitch-ui "$@"
        '';
      };
    in
    {
      config = lib.mkIf enabled {
        # Only the wrapper is installed. pkgs.opensnitch-ui deliberately stays out of the
        # profile: it is reachable through the wrapper's runtimeInputs, and installing it
        # would put a bare `opensnitch-ui` on PATH plus a second opensnitch_ui.desktop in
        # the same profile directory, leaving which one the launcher gets to buildEnv
        # collision order. Launching the bare binary is the bug this file exists to stop.
        home.packages = [ opensnitch-gui ];

        # Replaces the package's own entry, whose Exec calls opensnitch-ui directly. Icon
        # by store path because the package is not in the profile to resolve a bare name.
        xdg.desktopEntries.opensnitch_ui = {
          name = "OpenSnitch";
          genericName = "OpenSnitch Firewall";
          comment = "Interactive application firewall";
          exec = "opensnitch-gui";
          icon = "${pkgs.opensnitch-ui}/share/icons/hicolor/48x48/apps/opensnitch-ui.png";
          terminal = false;
          categories = [
            "System"
            "Security"
            "Monitor"
            "Network"
          ];
        };

        # The tray UI + event log. In "prompt" mode it autostarts (Install below); in
        # "log-only" mode the unit is defined but not wanted, so it never runs on its own
        # and `opensnitch-gui` is the way in.
        systemd.user.services.opensnitch-ui = {
          Unit = {
            Description = "OpenSnitch UI (application firewall prompts + event log)";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          # Autostart only in prompt mode. Omitting Install in log-only mode leaves the
          # unit available for `systemctl --user start opensnitch-ui` without auto-running.
          Install = lib.mkIf autostart { WantedBy = [ "graphical-session.target" ]; };
          Service = {
            ExecStart = "${opensnitch-gui}/bin/opensnitch-gui";
            Restart = "on-failure";
            RestartSec = 3;
          };
        };
      };
    };
}
