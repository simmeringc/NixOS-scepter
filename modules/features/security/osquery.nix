# osquery: scheduled persistence-surface polling (endpoint security plan Part 1,
# Layer 4 / Phase 4). SQL over the live system on a schedule, with DIFFERENTIAL logging:
# osqueryd logs only added/removed rows, so a persistence query that logs nothing is a
# clean bill of health and any new line is worth reading. The watchdog self-caps the
# worker (~200 MB / 10% CPU), so it is idle in practice. This is the "is anything new
# installed to autostart?" half of the KnockKnock/BlockBlock story; the on-demand report
# and the live alerts live in persistence.nix beside it.
{
  flake.modules.nixos.osquery =
    { config, lib, ... }:
    let
      cfg = config.my.security.osquery;
    in
    {
      options.my.security.osquery.enable =
        lib.mkEnableOption "osquery scheduled persistence-surface queries (differential logging)";

      config = lib.mkIf cfg.enable {
        services.osquery = {
          enable = true;
          settings = {
            options = {
              # Spread scheduled runs so they never all fire at once; log in UTC.
              schedule_splay_percent = 10;
              utc = true;
            };
            # Persistence surfaces. Hourly is plenty for "did something implant itself".
            schedule = {
              crontab = {
                query = "SELECT * FROM crontab;";
                interval = 3600;
              };
              startup_items = {
                query = "SELECT name, path, source, status, username FROM startup_items;";
                interval = 3600;
              };
              kernel_modules = {
                query = "SELECT name, size, used_by, status FROM kernel_modules;";
                interval = 3600;
              };
              # Infostealer/hijack primitive: LD_PRELOAD set in any process environment.
              ld_preload = {
                query = "SELECT pid, name, key, value FROM process_envs WHERE key = 'LD_PRELOAD';";
                interval = 3600;
              };
              # New setuid binaries are a classic privilege-persistence trick.
              suid_bin = {
                query = "SELECT path, username, groupname, permissions FROM suid_bin;";
                interval = 86400;
              };
              # SSH authorized_keys added for any user.
              authorized_keys = {
                query = "SELECT ak.uid, ak.key_file, ak.algorithm, ak.key FROM users u JOIN authorized_keys ak USING (uid);";
                interval = 3600;
              };
            };
          };
        };
      };
    };
}
