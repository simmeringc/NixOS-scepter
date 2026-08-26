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
              #
              # `process_envs` has exactly three columns: pid, key, value. The original
              # query selected a `name` column that does not exist there, so osqueryd
              # failed it every hour and logged nothing -- and under differential logging
              # a query that logs nothing is indistinguishable from a query that found
              # nothing. This check had therefore never run once since it was written.
              # Found 2026-08-25 in the breach-sweep follow-up; the tell was
              # `Error executing scheduled query ld_preload: no such column: name` in the
              # journal, which nothing was reading either.
              #
              # The join restores the intent, which was always to know WHICH process
              # carries the variable. Expect benign rows: Gecko applications (Thunderbird
              # here) set LD_PRELOAD=libmozsandbox.so for their own sandbox, so a healthy
              # system reads as a handful of those rather than zero.
              ld_preload = {
                query = "SELECT pe.pid, p.name, pe.key, pe.value FROM process_envs pe JOIN processes p USING (pid) WHERE pe.key = 'LD_PRELOAD';";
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
