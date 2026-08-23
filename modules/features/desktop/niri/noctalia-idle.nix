# Idle policy for the niri session: implements my.power.autoLock.minutes and the niri half
# of my.power.preventIdle.enable. The GNOME and KDE halves live in
# desktop/gnome/gnome-dconf.nix and desktop/kde/plasma-config.nix; niri itself has no idle
# handling at all, so on this workspace the whole job belongs to Noctalia.
#
# Noctalia's IdleService (Services/Power/IdleService.qml) watches ext-idle-notify-v1 - which
# niri implements - and runs three independent stages, each with its own timeout in SECONDS
# where 0 means that stage is off: screenOff (DPMS), lock (raises the same lock screen
# Mod+Shift+L raises over IPC), suspend (systemctl suspend). `idle.enabled` gates all three
# at once. A stage that fires first shows a fade-to-black for idle.fadeDuration seconds and
# any input cancels it, so the wall-clock lock lands that many seconds after lockTimeout.
#
# The monitors are Quickshell IdleMonitors, which respect idle inhibitors by default, and
# niri implements zwp_idle_inhibit_manager_v1: a video player or game holding an inhibitor
# holds the lock off. That is the behaviour we want and the reason to lock through the
# compositor's idle protocol rather than a timer.
#
# Only the four keys that ARE the policy are declared: enabled and the three timeouts. The
# fade duration and the optional shell hooks (lockCommand, screenOffCommand, ...) stay
# app-managed, because they are per-taste and empty here. Same jq MERGE shape as the clock
# and dock syncs (noctalia-clock.nix, noctalia-dock.nix): settings.json is Noctalia's own
# file and no IPC verb reaches the idle block, so the reproducible path is to preserve every
# other key and write atomically. The repo wins on every login - change the timeout here,
# not in Noctalia's Idle settings panel, because a UI edit is reasserted at the next login.
#
# Gated on the niri desktop; the osConfig reads use `or` defaults for the standalone Home
# Manager path, same reason as gnome-dconf.nix.
{
  flake.modules.homeManager.niri =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";
      preventIdle = osConfig.my.power.preventIdle.enable or false;
      autoLockMinutes = osConfig.my.power.autoLock.minutes or 0;

      # preventIdle zeroes the two stages that take the machine or the panels down; the lock
      # stage answers only to its own dial. With preventIdle off there is no repo dial for
      # the other two, so they get Noctalia's stock timeouts (Assets/settings-default.json),
      # restated here because the block is declared as a whole rather than half-pinned.
      idleSettings = {
        lockTimeout = autoLockMinutes * 60;
        screenOffTimeout = if preventIdle then 0 else 600;
        suspendTimeout = if preventIdle then 0 else 1800;
      };

      # Cheaper than leaving the service running with every stage at 0, and it is what the
      # Idle panel's master switch shows.
      idleBlock = idleSettings // {
        enabled = lib.any (t: t > 0) (lib.attrValues idleSettings);
      };

      setNoctaliaIdle = pkgs.writeShellApplication {
        name = "noctalia-set-idle";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"
          idle='${builtins.toJSON idleBlock}'
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if [ "$(jq --argjson idle "$idle" -r '
                     .idle as $cur
                     | $idle | to_entries | all(.[]; $cur[.key] == .value)' "$settings" 2>/dev/null)" = "true" ]; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq --argjson idle "$idle" '.idle = ((.idle // {}) + $idle)' "$settings" > "$tmp" 2>/dev/null; then
                mv "$tmp" "$settings"
                exit 0
              fi
              rm -f "$tmp"
            fi
            sleep 1
          done
          exit 0
        '';
      };
    in
    {
      config = lib.mkIf onNiri {
        systemd.user.services.noctalia-idle = {
          Unit = {
            Description = "Set the Noctalia idle timeouts (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            After = [ "noctalia-shell.service" ];
            Requires = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${setNoctaliaIdle}/bin/noctalia-set-idle";
          };
        };
      };
    };
}
