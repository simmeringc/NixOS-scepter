# Early memory warning, the human layer above earlyoom's last-resort kill
# (base/earlyoom.nix): a minutely user timer that sends a desktop notification when
# available memory drops below 10%, with a 10-minute cooldown so a long high-memory
# session nags once, not sixty times. The point is to let the user close something
# themselves long before earlyoom (4%) would choose for them. Graphical-role gated
# like the other user-facing monitors here.
{
  flake.modules.homeManager.ram-alert =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      ramAlert = pkgs.writeShellApplication {
        name = "ram-alert";
        runtimeInputs = with pkgs; [
          gawk
          coreutils
          libnotify
        ];
        text = ''
          avail=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)
          total=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
          pct=$((avail * 100 / total))
          ((pct < 10)) || exit 0

          # Cooldown stamp lives in the runtime dir, so it resets each login.
          stamp="''${XDG_RUNTIME_DIR:-/tmp}/ram-alert.last"
          now=$(date +%s)
          last=$(cat "$stamp" 2>/dev/null || echo 0)
          ((now - last >= 600)) || exit 0
          printf '%s' "$now" > "$stamp"

          notify-send --urgency=critical --app-name=ram-alert \
            "Memory low: ''${pct}% available" \
            "Close or restart something heavy. earlyoom only steps in near total exhaustion (~4%)."
        '';
      };
    in
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        systemd.user.services.ram-alert = {
          Unit.Description = "warn when available memory drops below 10%";
          Service = {
            Type = "oneshot";
            ExecStart = lib.getExe ramAlert;
          };
        };
        systemd.user.timers.ram-alert = {
          Unit.Description = "minutely low-memory check";
          Timer = {
            OnBootSec = "2min";
            OnUnitActiveSec = "1min";
          };
          Install.WantedBy = [ "timers.target" ];
        };
      };
    };
}
