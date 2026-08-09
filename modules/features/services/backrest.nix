# Backrest: FOSS web dashboard for restic (snapshot browser, one-click restore,
# manual runs) at http://localhost:9898. VIEWER ONLY in this setup: the schedule and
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
      options.my.services.backrest.enable = lib.mkEnableOption "Backrest web dashboard for the restic backups (localhost:9898, viewer/restore only; scheduling stays in restic.nix)";

      config = lib.mkIf cfg.enable {
        # Same secrets restic.nix declares, chowned to the user so the user-level
        # daemon can read them. Root's backup units are unaffected (root reads
        # regardless of owner); declared here too so Backrest works even if the
        # restic feature is toggled off.
        sops.secrets."restic/password".owner = "simmeringc";
        sops.secrets."restic/b2-env".owner = "simmeringc";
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
      systemd.user.services.backrest = {
        Unit.Description = "Backrest web UI for restic (localhost:9898)";
        Service = {
          # B2 credentials for any restic process Backrest spawns; the repo password
          # is referenced by path. In the UI, add each repo (b2:<bucket>:documents,
          # b2:<bucket>:home) and leave credentials to the environment.
          EnvironmentFile = "/run/secrets/restic/b2-env";
          Environment = [
            "RESTIC_PASSWORD_FILE=/run/secrets/restic/password"
            # Loopback-only bind: the UI is for this machine (no auth configured, so
            # it must never listen beyond localhost; revisit if it should serve the
            # tailnet, which would want Backrest's auth enabled).
            "BACKREST_PORT=127.0.0.1:9898"
            # Pin restic to the nixpkgs package; otherwise Backrest downloads its own
            # binary at runtime, which is exactly the impurity Nix exists to avoid.
            "BACKREST_RESTIC_COMMAND=${pkgs.restic}/bin/restic"
          ];
          ExecStart = "${pkgs.backrest}/bin/backrest";
          Restart = "on-failure";
          RestartSec = 10;
        };
        Install.WantedBy = [ "default.target" ];
      };
    };
}
