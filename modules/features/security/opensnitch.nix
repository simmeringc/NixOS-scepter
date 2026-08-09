# OpenSnitch: application-level outbound firewall (endpoint security plan Part 1,
# Layer 3 / Phase 3). The LuLu equivalent: it attributes outbound connections to the
# process that made them and can prompt/allow/deny per app. Here it runs as VISIBILITY,
# not enforcement (Layer 3 principle): Linux has no app identity, so an allowed binary
# is an open proxy; the value is seeing the surprise phone-home, not building a boundary.
# Cross-layer per README.md §5.3: the daemon is system, the UI is a user service.
#
# Fail-OPEN on purpose (DefaultAction = allow): on niri there is no XWayland, and the Qt
# UI's prompts can render behind windows under Wayland, so a fail-closed default could
# silently block traffic with no visible prompt. Start permissive, watch the event log,
# and only tighten with declared rules once the fleet is understood (live soak).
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
      options.my.security.opensnitch.enable =
        lib.mkEnableOption "OpenSnitch application firewall (visibility mode, fail-open)";

      config = lib.mkIf cfg.enable {
        services.opensnitch = {
          enable = true;
          settings = {
            DefaultAction = "allow"; # fail-open: never silently block without a visible prompt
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
      enabled =
        (osConfig.my.security.opensnitch.enable or false) && (osConfig.my.roles.graphical or false);
    in
    {
      config = lib.mkIf enabled {
        # The tray UI + event log. Runs in the graphical session; it must be up to answer
        # any prompt (otherwise DefaultAction applies). Qt forced to Wayland: niri runs no
        # XWayland, so the upstream "force xcb" Wayland workaround is not available here.
        # Popup mispositioning under Wayland is a known limit (see plan Layer 3); the log
        # is the primary value. This is one of the live-verify items.
        systemd.user.services.opensnitch-ui = {
          Unit = {
            Description = "OpenSnitch UI (application firewall prompts + event log)";
            PartOf = [ "graphical-session.target" ];
            After = [ "graphical-session.target" ];
          };
          Install.WantedBy = [ "graphical-session.target" ];
          Service = {
            ExecStart = "${pkgs.opensnitch-ui}/bin/opensnitch-ui";
            Environment = [ "QT_QPA_PLATFORM=wayland" ];
            Restart = "on-failure";
            RestartSec = 3;
          };
        };
      };
    };
}
