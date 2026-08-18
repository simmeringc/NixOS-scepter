# Keep Noctalia's dock off. Noctalia ships an auto-hide dock (bottom edge, reveals on
# pointer hover) enabled by default; this desktop doesn't use it — the bar plus the
# launcher cover app switching, and the reveal-on-hover pane at the bottom edge reads
# as a surprise pop-up, not a feature. There is no IPC verb for the dock, so like the
# night light (noctalia-nightlight.nix) the reproducible path is a jq MERGE into Noctalia's
# app-managed settings.json (README.md §6.3): preserve every other key, write atomically.
# Noctalia watches the file and applies the change live; worst case next shell start.
# The repo wins on every login: a dock enabled via Noctalia's UI is re-disabled at the
# next login. Gated on the niri desktop; the osConfig read uses an `or` default for the
# standalone Home Manager path (README.md §5.4).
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

      # Same idempotent merge shape as noctalia-set-nightlight: wait up to 30s for
      # Noctalia to create the file, exit early when already correct, temp-file rename
      # for atomicity, give up quietly if the file never appears.
      setNoctaliaDock = pkgs.writeShellApplication {
        name = "noctalia-set-dock";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          settings="$HOME/.config/noctalia/settings.json"
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if [ "$(jq -r '.dock.enabled // false' "$settings" 2>/dev/null)" = "false" ]; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '.dock.enabled = false' "$settings" > "$tmp" 2>/dev/null; then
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
        # Oneshot bound to noctalia-shell, the same shape as the wallpaper, color-scheme,
        # and night-light syncs: runs once the shell is up, re-runs whenever it restarts.
        systemd.user.services.noctalia-dock = {
          Unit = {
            Description = "Disable the Noctalia dock (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            After = [ "noctalia-shell.service" ];
            Requires = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${setNoctaliaDock}/bin/noctalia-set-dock";
          };
        };
      };
    };
}
