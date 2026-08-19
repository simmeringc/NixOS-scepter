# Backup-status bar widget: a first-party Noctalia plugin (plugin/ beside this file)
# putting ambient backup health in the bar: last-run age and result for each restic
# job (ssd1 and hdd1, one per disk), polled from systemd every 60s, click opens the
# Airlock (`airlock gui`). Degrades gracefully when a job does not exist yet
# (shows a dim "off", never an error), which is what lets it ship before hdd1 does.
# See subsystems/storage/2026-08-08_backup-encryption-plan.md for the layer it watches.
#
# The click used to open Backrest on localhost:9898. Backrest was removed 2026-08-17
# because it was the only reason the restic repo password had to be user-readable.
#
# Packaging mirrors niri-desktops/niri-desktops.nix exactly: authored config we
# iterate on, so per-FILE out-of-store symlinks into a real plugin dir (Noctalia must
# be able to write settings.json beside them; README.md §6.3), edits live on the next
# shell restart. Enable + bar PRESENCE via the same jq-merge login oneshot as the
# cheatsheet and desktops plugins: idempotent, atomic, merge-only. This module no
# longer pins a position: the widget pinned right[0] until 2026-08-18, when it joined
# the QML apps group (noctalia-apps-group/), whose oneshot lifts it into the group run
# and whose state file records where a drag left it. Here it is only ensured to exist
# somewhere in the right cluster, exactly once.
#
# Gated to niri like the other Noctalia pieces; merges into flake.modules.homeManager.niri.
# The osConfig read uses an `or` default for the standalone Home Manager path (README.md §5.4).
#
# The plugin id is `sc-`-prefixed: ids are a flat global namespace shared with
# Noctalia's registry, and an unprefixed one lets an upstream plugin of the same id
# claim it and offer an "update" that replaces this one. See privacy-indicator.nix.
{
  flake.modules.homeManager.niri =
    {
      osConfig,
      config,
      pkgs,
      lib,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      placeBackupStatus = pkgs.writeShellApplication {
        name = "noctalia-place-backup-status";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          plugins="$HOME/.config/noctalia/plugins.json"
          settings="$HOME/.config/noctalia/settings.json"

          # 1. Enable the plugin in plugins.json. Merge-only, with retries because
          # Noctalia creates the file on first run.
          for _ in $(seq 1 30); do
            if [ -f "$plugins" ]; then
              if [ "$(jq -r '.states["sc-backup-status"].enabled // false' "$plugins" 2>/dev/null)" != "true" ]; then
                tmp="$(mktemp "$plugins.XXXXXX")"
                if jq '.states["sc-backup-status"] = ((.states["sc-backup-status"] // {}) + {enabled: true})' "$plugins" > "$tmp" 2>/dev/null; then
                  mv "$tmp" "$plugins"
                else
                  rm -f "$tmp"
                fi
              fi
              break
            fi
            sleep 1
          done

          # 2. Ensure the bar widget exists exactly once, in the right cluster.
          # Presence only (appended at the end when missing): position and order are
          # the QML apps group's job (noctalia-apps-group/), whose oneshot runs after
          # this one. Same idempotent merge shape as the disk-manager widget.
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if jq -e '
                    def me: .id == "plugin:sc-backup-status";
                    ([.bar.widgets.right[]?] | map(select(me)) | length == 1)
                    and ([.bar.widgets.left[]?, .bar.widgets.center[]?] | any(me) | not)
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    def me: .id == "plugin:sc-backup-status";
                    ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                       | map(select(me)) | .[0]) as $found
                    | ($found // {"id": "plugin:sc-backup-status"}) as $w
                    | .bar.widgets.right  = (((.bar.widgets.right // []) | map(select(me | not))) + [$w])
                    | .bar.widgets.left   = ((.bar.widgets.left   // []) | map(select(me | not)))
                    | .bar.widgets.center = ((.bar.widgets.center // []) | map(select(me | not)))
                  ' "$settings" > "$tmp" 2>/dev/null; then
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
        # Per-FILE out-of-store symlinks (not a dir symlink) so the plugin dir stays a
        # real writable dir for Noctalia's settings.json; see niri-desktops.nix for
        # the failure mode that rule comes from.
        xdg.configFile."noctalia/plugins/sc-backup-status/manifest.json".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/backup-status/plugin/manifest.json";
        xdg.configFile."noctalia/plugins/sc-backup-status/Main.qml".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/backup-status/plugin/Main.qml";
        xdg.configFile."noctalia/plugins/sc-backup-status/BarWidget.qml".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/backup-status/plugin/BarWidget.qml";

        # Login oneshot bound to noctalia-shell (same shape as the cheatsheet and
        # desktops oneshots): runs once the shell is up, re-runs on shell restart.
        systemd.user.services.noctalia-backup-status = {
          Unit = {
            Description = "Enable and place the Noctalia backup-status widget (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            # Presence only, so ordering against the other placement oneshots no
            # longer matters; the privacy dot still lists this unit in its After for
            # the chain that existed before 2026-08-18, which is harmless.
            After = [ "noctalia-shell.service" ];
            Requires = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${placeBackupStatus}/bin/noctalia-place-backup-status";
          };
        };
      };
    };
}
