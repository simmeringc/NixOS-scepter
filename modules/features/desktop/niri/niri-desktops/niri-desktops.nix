# Desktops for niri: macOS-Spaces-style groups of workspace lanes, shipped as a
# first-party Noctalia plugin (plugin/ beside this file). A desktop is anchored by a
# "desk:<label>" named workspace declared in config.kdl (the single source of truth:
# add/rename/remove a desktop by editing those declarations, niri hot-reloads them).
# The plugin tracks the last-focused lane per desktop, answers the config.kdl keybinds
# over Noctalia IPC (plugin:niri-desktops switchTo/next/prev/moveColumnTo/newLane), and
# shows a clickable switcher strip under the top bar while the niri overview is open.
#
# Packaging differs from niri-keybind-cheatsheet.nix deliberately: that plugin is
# third-party QML pinned by rev, while this one is authored config we iterate on, so it
# is an OUT-OF-STORE symlink straight to the working tree (README.md §6.3). Editing
# plugin/ takes effect on the next Noctalia restart, no rebuild needed.
#
# Enable (concern 2): the plugin's ON state lives in ~/.config/noctalia/plugins.json,
# an app-managed file. Same jq-merge login oneshot as the cheatsheet: idempotent,
# atomic, merge-only, so the plugin is enabled reproducibly instead of a manual GUI
# step. Noctalia reads it at shell start, so on a truly fresh machine the plugin loads
# on the second shell start, once plugins.json has persisted enabled=true.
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

      enableDesktops = pkgs.writeShellApplication {
        name = "noctalia-enable-niri-desktops";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          plugins="$HOME/.config/noctalia/plugins.json"

          # Enable the plugin in plugins.json. Merge-only: preserve everything else, and
          # retry because Noctalia creates the file on first run.
          for _ in $(seq 1 30); do
            if [ -f "$plugins" ]; then
              if [ "$(jq -r '.states["niri-desktops"].enabled // false' "$plugins" 2>/dev/null)" != "true" ]; then
                tmp="$(mktemp "$plugins.XXXXXX")"
                if jq '.states["niri-desktops"] = ((.states["niri-desktops"] // {}) + {enabled: true})' "$plugins" > "$tmp" 2>/dev/null; then
                  mv "$tmp" "$plugins"
                else
                  rm -f "$tmp"
                fi
              fi
              break
            fi
            sleep 1
          done
          exit 0
        '';
      };
    in
    {
      config = lib.mkIf onNiri {
        # Drop-in plugin dir, symlinked to the working tree so plugin edits are live on
        # the next Noctalia restart (out-of-store, README.md §6.3).
        xdg.configFile."noctalia/plugins/niri-desktops".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/niri-desktops/plugin";

        # Login oneshot bound to noctalia-shell (same shape as noctalia-cheatsheet in
        # niri-keybind-cheatsheet.nix): runs once the shell is up, re-runs on restart.
        systemd.user.services.noctalia-niri-desktops = {
          Unit = {
            Description = "Enable the Noctalia niri-desktops plugin (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            After = [ "noctalia-shell.service" ];
            Requires = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${enableDesktops}/bin/noctalia-enable-niri-desktops";
          };
        };
      };
    };
}
