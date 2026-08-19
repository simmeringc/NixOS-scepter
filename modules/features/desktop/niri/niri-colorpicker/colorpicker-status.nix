# Colorpicker-status bar widget: a first-party Noctalia plugin (plugin/ beside this
# file) that shows an icon while the resident Eyedropper instance is alive. Eyedropper
# (niri-colorpicker.nix) is single-instance: the first Caps+E launches a process that
# then stays resident holding the session's color history in memory, and this widget is
# the visible handle on that residency — RSS and uptime on hover, click opens the app,
# middle-click quits it. Without it the only evidence a ~170 MB process is sitting in
# the session is `ps`.
#
# A separate module from niri-colorpicker.nix only for packaging: same feature, same
# plugin/ directory convention as backup-status/.
#
# Packaging mirrors backup-status.nix: authored config we iterate on, so per-FILE
# out-of-store symlinks into a real plugin dir (Noctalia must be able to write
# settings.json beside them; README.md §6.3), edits live on the next shell restart.
# Enable + bar placement via the same jq-merge login oneshot: idempotent, atomic,
# merge-only. Unlike the privacy dot and backup status this widget asserts PRESENCE
# only, never a position: it is invisible (zero width) whenever Eyedropper is not
# running, so where it sits barely matters, and appending leaves the [0]-pinning chain
# (privacy dot, backup) and the bar-order tail alone. noctalia-bar-order.nix orders
# after this unit so the tail still settles last and the widget lands with the
# read-only status run.
#
# The plugin id is `sc-`-prefixed for the same registry-collision reason as the other
# first-party plugins (see backup-status.nix).
#
# Gated to niri like the other Noctalia pieces; merges into flake.modules.homeManager.niri.
# The osConfig read uses an `or` default for the standalone Home Manager path (README.md §5.4).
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

      placeColorpickerStatus = pkgs.writeShellApplication {
        name = "noctalia-place-colorpicker-status";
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
              if [ "$(jq -r '.states["sc-colorpicker-status"].enabled // false' "$plugins" 2>/dev/null)" != "true" ]; then
                tmp="$(mktemp "$plugins.XXXXXX")"
                if jq '.states["sc-colorpicker-status"] = ((.states["sc-colorpicker-status"] // {}) + {enabled: true})' "$plugins" > "$tmp" 2>/dev/null; then
                  mv "$tmp" "$plugins"
                else
                  rm -f "$tmp"
                fi
              fi
              break
            fi
            sleep 1
          done

          # 2. Ensure the widget exists exactly once, in the right cluster, keeping its
          # settings object if a copy exists anywhere. Appended, not pinned: the
          # bar-order oneshot runs after this and lifts its declared tail to the end,
          # which settles this widget just left of it, with the status widgets.
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if jq -e '
                    def me: .id == "plugin:sc-colorpicker-status";
                    ([.bar.widgets.right[]?] | map(select(me)) | length == 1)
                    and ([.bar.widgets.left[]?, .bar.widgets.center[]?] | any(me) | not)
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    def me: .id == "plugin:sc-colorpicker-status";
                    ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                       | map(select(me)) | .[0]) as $found
                    | ($found // {"id": "plugin:sc-colorpicker-status"}) as $w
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
        xdg.configFile."noctalia/plugins/sc-colorpicker-status/manifest.json".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/niri-colorpicker/plugin/manifest.json";
        xdg.configFile."noctalia/plugins/sc-colorpicker-status/Main.qml".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/niri-colorpicker/plugin/Main.qml";
        xdg.configFile."noctalia/plugins/sc-colorpicker-status/BarWidget.qml".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/niri-colorpicker/plugin/BarWidget.qml";

        # Login oneshot bound to noctalia-shell (same shape as the backup-status
        # oneshot): runs once the shell is up, re-runs on shell restart.
        systemd.user.services.noctalia-colorpicker-status = {
          Unit = {
            Description = "Enable and place the Noctalia colorpicker-status widget (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            After = [ "noctalia-shell.service" ];
            Requires = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${placeColorpickerStatus}/bin/noctalia-place-colorpicker-status";
          };
        };
      };
    };
}
