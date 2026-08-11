# Workspace layout observer: see how the niri scrolling layout is actually arranged,
# and put a saved arrangement back.
#
# Three pieces over one data plane:
#   - wslayout (wslayout.sh), the CLI. Builds the layout model from niri's IPC and
#     owns capture/restore. Everything else is a view of `wslayout show --json`, so
#     what the bar draws, what the window draws, and what a terminal prints can never
#     disagree.
#   - console/, a standalone Quickshell window (`wslayout gui` or the desktop entry):
#     the full map, proportionally drawn, plus preset management.
#   - plugin/, a Noctalia bar widget: a live mini-map of the focused lane, click for
#     lanes + presets, middle-click straight to the window.
#
# Why niri's IPC rather than Noctalia's CompositorService: only niri reports
# layout.pos_in_scrolling_layout, and the column/row grid is the entire subject.
#
# Restore is a heuristic and says so: windows are matched to the preset by app_id and
# title, missing ones are respawned from the argv captured off /proc while the process
# was alive, and anything unmatched is reported rather than faked. It restores the
# ARRANGEMENT, not application state.
#
# Packaging mirrors backup-status/ and airlock/: the CLI is a writeShellApplication,
# the console is a whole-dir out-of-store symlink (nothing writes into a quickshell
# config dir), and the plugin is per-FILE out-of-store symlinks because Noctalia
# writes settings.json into the plugin dir and a dir symlink makes that write fail
# silently (README.md §6.3; see niri-desktops.nix for the failure that rule comes
# from). QML and shell edits go live without a rebuild.
#
# Gated to niri, merged into flake.modules.homeManager.niri with no option of its own,
# the same call backup-status makes: it is part of the niri desktop rather than a
# feature to turn on. The osConfig read uses an `or` default for the standalone Home
# Manager path (README.md §5.4).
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

      featureSrc = "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/workspace-layout";
      pluginSrc = "${featureSrc}/plugin";
      consoleSrc = "${featureSrc}/console";

      wslayout = pkgs.writeShellApplication {
        name = "wslayout";
        runtimeInputs = [
          pkgs.niri # the entire data plane: niri msg --json / niri msg action
          pkgs.jq
          pkgs.coreutils # date, seq, mktemp, basename, tr, uname, sleep
          pkgs.util-linux # column, for `wslayout list`
          pkgs.gnugrep # StartupWMClass lookup in .desktop files
          pkgs.quickshell # qs, for `wslayout gui`
        ];
        text = builtins.readFile ./wslayout.sh;
      };

      placeWorkspaceLayout = pkgs.writeShellApplication {
        name = "noctalia-place-workspace-layout";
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
              if [ "$(jq -r '.states["sc-workspace-layout"].enabled // false' "$plugins" 2>/dev/null)" != "true" ]; then
                tmp="$(mktemp "$plugins.XXXXXX")"
                if jq '.states["sc-workspace-layout"] = ((.states["sc-workspace-layout"] // {}) + {enabled: true})' "$plugins" > "$tmp" 2>/dev/null; then
                  mv "$tmp" "$plugins"
                else
                  rm -f "$tmp"
                fi
              fi
              break
            fi
            sleep 1
          done

          # 2. Pin the bar widget to right[0] and ensure it appears nowhere else.
          # Identical merge shape to backup-status/privacy-indicator; running last in
          # the placement chain is what puts this leftmost in the right cluster.
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if jq -e '
                    def me: .id == "plugin:sc-workspace-layout";
                    (.bar.widgets.right[0].id == "plugin:sc-workspace-layout")
                    and ([.bar.widgets.left[]?, .bar.widgets.center[]?] | any(me) | not)
                    and ([.bar.widgets.right[]?] | map(select(me)) | length == 1)
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    def me: .id == "plugin:sc-workspace-layout";
                    ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                       | map(select(me)) | .[0]) as $found
                    | ($found // {"id": "plugin:sc-workspace-layout"}) as $w
                    | .bar.widgets.right  = ([$w] + ((.bar.widgets.right // []) | map(select(me | not))))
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
        home.packages = [
          wslayout
          pkgs.quickshell # `qs`, which `wslayout gui` execs
        ];

        # The console. Whole-dir out-of-store symlink: unlike the Noctalia plugin dir
        # below, nothing writes into a quickshell config dir, so per-file links buy
        # nothing. QML edits go live on next launch, no rebuild.
        xdg.configFile."quickshell/wslayout-console".source =
          config.lib.file.mkOutOfStoreSymlink consoleSrc;

        xdg.desktopEntries.wslayout = {
          name = "Workspace Layout";
          genericName = "Layout observer";
          comment = "See how the niri workspace layout is arranged; save and restore arrangements";
          exec = "wslayout gui";
          terminal = false;
          categories = [
            "System"
            "Utility"
          ];
        };

        # Per-FILE out-of-store symlinks (not a dir symlink) so the plugin dir stays a
        # real writable dir for Noctalia's settings.json.
        xdg.configFile."noctalia/plugins/sc-workspace-layout/manifest.json".source =
          config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/manifest.json";
        xdg.configFile."noctalia/plugins/sc-workspace-layout/Main.qml".source =
          config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/Main.qml";
        xdg.configFile."noctalia/plugins/sc-workspace-layout/BarWidget.qml".source =
          config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/BarWidget.qml";

        systemd.user.services.noctalia-workspace-layout = {
          Unit = {
            Description = "Enable and place the Noctalia workspace-layout widget (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            # Last in the deterministic placement chain (airlock -> backup-status ->
            # privacy-indicator -> this). Each pins itself to right[0], so the one
            # that runs last ends up leftmost; running last is what puts the layout
            # mini-map at the inner edge of the right cluster, beside the workspace
            # pills it describes. Ordering-only; a missing unit is skipped.
            After = [
              "noctalia-shell.service"
              "noctalia-airlock.service"
              "noctalia-backup-status.service"
              "noctalia-privacy-indicator.service"
            ];
            Requires = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${placeWorkspaceLayout}/bin/noctalia-place-workspace-layout";
          };
        };
      };
    };
}
