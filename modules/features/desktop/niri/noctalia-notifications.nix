# Make Noctalia honor notification expire timeouts (respectExpireTimeout = true).
#
# The notification contract (subsystems/notifications/) hangs prompts' lifetimes on the
# `-t` expire timeout: a quit confirmation lives exactly its 2.5s double-press window, a
# capture pick exactly its 10s timeout. Noctalia's DEFAULT is respectExpireTimeout =
# false, which substitutes its own per-urgency durations (normal = 8s) and makes every
# timed prompt lie about its window -- found live 2026-08-18 when the quit prompt
# outlived the gate by 5.5s. Notifications that pass no -t are unaffected: the daemon's
# per-urgency defaults still apply to them.
#
# Same jq-merge login oneshot as noctalia-nightlight.nix (README.md §6.3): idempotent,
# atomic, merge-only, retries while Noctalia creates the file, gives up quietly.
# Noctalia watches settings.json, so the change applies live. The repo wins on every
# login: set this here, not in Noctalia's UI. Gated on the niri desktop; the osConfig
# read uses an `or` default for the standalone Home Manager path (README.md §5.4).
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

      setNoctaliaNotifications = pkgs.writeShellApplication {
        name = "noctalia-set-notifications";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if [ "$(jq -r '.notifications.respectExpireTimeout // false' "$settings" 2>/dev/null)" = "true" ]; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '.notifications.respectExpireTimeout = true' "$settings" > "$tmp" 2>/dev/null; then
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
        systemd.user.services.noctalia-notifications = {
          Unit = {
            Description = "Make Noctalia honor notification expire timeouts (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            After = [ "noctalia-shell.service" ];
            Requires = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${setNoctaliaNotifications}/bin/noctalia-set-notifications";
          };
        };
      };
    };
}
