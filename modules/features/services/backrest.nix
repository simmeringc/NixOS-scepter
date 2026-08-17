# Backrest: FOSS web dashboard for restic (snapshot browser, one-click restore,
# manual runs) at http://localhost:9898, socket-activated: it spins up on first
# visit and back down after 10 idle minutes. VIEWER ONLY in this setup: the schedule and
# retention live declaratively in restic.nix, so never create Backrest "plans" for
# these repos, or two schedulers will fight over the same repositories (Backrest
# plans would also prune by their own rules). Repo connections are configured once
# in the UI and stored app-managed per README.md §6.3; the B2 credentials and repo
# password reach spawned restic processes via the service environment below, from
# the same sops secrets the backup units use. Cross-layer feature (§5.3): nixos side
# hands the user the secrets, homeManager side runs the daemon.
{
  flake.modules.nixos.backrest =
    { config, lib, ... }:
    let
      cfg = config.my.services.backrest;
    in
    {
      # Slated for retirement: subsystems/backups/2026-08-16_storage-health-plan.md phase
      # S3 replaces this with a section of the Airlock console plus a `restic mount`
      # wrapper. Do not invest here. Do not remove it either until that plan's S2 has
      # restored a real file, because this is the working restore path until then.
      options.my.services.backrest.enable =
        lib.mkEnableOption "Backrest web dashboard for the restic backups (localhost:9898, viewer/restore only; scheduling stays in restic.nix)";

      config = lib.mkIf cfg.enable {
        # Same secrets restic.nix declares, chowned to the user so the user-level
        # daemon can read them. Root's backup units are unaffected (root reads
        # regardless of owner); declared here too so Backrest works even if the
        # restic feature is toggled off.
        #
        # The ssd1 B2 key ONLY, deliberately. Each bucket has its own scoped key and
        # systemd cannot carry two sets of B2_ACCOUNT_* in one process anyway, so this
        # picks the one worth having: the archive's key stays root-only rather than
        # sitting in a user-readable file for a dashboard's convenience. To browse the
        # hdd1 repo here, paste its key into that repo's env in the Backrest UI.
        sops.secrets."restic/password".owner = "simmeringc";
        sops.secrets."restic/b2-env-ssd1".owner = "simmeringc";
      };
    };

  flake.modules.homeManager.backrest =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    # `or false` so the standalone homeConfigurations output (§5.4), whose osConfig
    # stub only defines my.roles, still evaluates.
    lib.mkIf (osConfig.my.services.backrest.enable or false) {
      # On-demand, not resident: nothing runs until the first visit to :9898. A
      # socket unit owns the public port; the first connection starts a proxy, the
      # proxy pulls up Backrest (on the internal port below), and when the proxy has
      # seen no connections for 10 minutes it exits, taking Backrest down with it
      # (StopWhenUnneeded). The daemon is a dashboard, so it earns CPU/RAM only
      # while a browser is actually looking at it.
      systemd.user.services.backrest = {
        Unit = {
          Description = "Backrest web UI for restic (behind backrest-proxy on localhost:9898)";
          # Stop again once the proxy (the only unit that Requires us) is gone.
          StopWhenUnneeded = true;
        };
        Service = {
          # B2 credentials for any restic process Backrest spawns; the repo password
          # is referenced by path. In the UI, add b2:simmeringc-ssd1 and leave its
          # credentials to the environment. b2:simmeringc-hdd1 needs its own key
          # entered per-repo in the UI, for the reason in the nixos half above.
          EnvironmentFile = "/run/secrets/restic/b2-env-ssd1";
          Environment = [
            "RESTIC_PASSWORD_FILE=/run/secrets/restic/password"
            # Internal port, loopback only; the socket below is the real front door
            # on 9898. No auth configured, so neither may ever listen beyond
            # localhost (revisit both if this should serve the tailnet).
            "BACKREST_PORT=127.0.0.1:9897"
            # Pin restic to the nixpkgs package; otherwise Backrest downloads its own
            # binary at runtime, which is exactly the impurity Nix exists to avoid.
            "BACKREST_RESTIC_COMMAND=${pkgs.restic}/bin/restic"
          ];
          ExecStart = "${pkgs.backrest}/bin/backrest";
          Restart = "on-failure";
          RestartSec = 10;
        };
        # No Install section: only ever started by backrest-proxy.
      };

      # The activation shim: socket-started, forwards 9898 -> 9897, exits when idle.
      systemd.user.services.backrest-proxy = {
        Unit = {
          Description = "socket-activated proxy that spins Backrest up on demand";
          Requires = [ "backrest.service" ];
          After = [ "backrest.service" ];
        };
        Service = {
          # Backrest signals no readiness, so wait for its port before forwarding
          # the first (already-accepted) connection; otherwise the first click in a
          # browser races the daemon's startup and loses.
          ExecStartPre = "${pkgs.bash}/bin/bash -c 'for _ in $(seq 50); do ${pkgs.curl}/bin/curl -sf -o /dev/null http://127.0.0.1:9897 && exit 0; sleep 0.2; done; exit 1' ";
          ExecStart = "${pkgs.systemd}/lib/systemd/systemd-socket-proxyd --exit-idle-time=10min 127.0.0.1:9897";
        };
      };

      systemd.user.sockets.backrest-proxy = {
        Socket.ListenStream = "127.0.0.1:9898";
        Install.WantedBy = [ "sockets.target" ];
      };
    };
}
