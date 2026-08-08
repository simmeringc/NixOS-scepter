# Desktops for niri: macOS-Spaces-style isolated groups of workspace lanes, shipped as
# a first-party Noctalia plugin (plugin/ beside this file). Desktops are RUNTIME state:
# recorded in the plugin's settings (seeded 1-3 on a fresh machine), marked by
# "desk:<label>" anchor workspaces the plugin creates and recreates at login, and a
# no-anchor bootstrap infers desktops from lane names if anchors are ever lost. Nothing
# is declared in config.kdl (a declared anchor would resurrect on every config reload,
# which is what made removing desktops impossible). The plugin keeps the
# active desktop's lanes on the monitor and parks everyone else's on the virtual output,
# remembers the last-focused lane per desktop, answers the config.kdl keybinds over
# Noctalia IPC (switchTo/next/prev/moveWindowTo/addDesktop/renameDesktop/removeDesktop/
# closeDesktop), shows a clickable switcher strip under the top bar while the niri
# overview is open (right-click a pill to rename, middle-click to close the desktop's
# windows; names are display-only settings, anchors stay immutable), flashes an
# OSD-style toast with the desktop name after each switch, and puts the active
# desktop's name in the bar next to the Workspace pills (bar widget, pinned by the
# oneshot below). Runtime-added desktops (Mod+Alt+N) are remembered in plugin settings,
# recreated at login, and removed automatically when a middle-click close empties them.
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
# Hard isolation (concern 3): true hiding needs a second output, because niri's overview,
# Mod+Page_Up/Down, and the workspace strip are all strictly per-output. The vkms kernel
# module provides a virtual DRM connector (Virtual-1) that niri drives like a real monitor;
# config.kdl parks it far outside the pointer-reachable layout. Inactive desktops' lanes
# live there, so the real monitor only ever shows the active desktop. Loaded via
# boot.kernelModules (systemd-modules-load), nixos class below.
#
# Gated to niri like the other Noctalia pieces; merges into flake.modules.homeManager.niri
# (plugin) and flake.modules.nixos.desktop (vkms, beside niri.nix's system pieces).
# The osConfig read uses an `or` default for the standalone Home Manager path (README.md §5.4).
{
  flake.modules.nixos.desktop =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      # The parking display for hidden desktops. vkms is inert beyond providing the
      # virtual connector; nothing else in the system uses it.
      #
      # Loaded LATE (after the niri session is up), NOT via boot.kernelModules: on a cold
      # boot an early process (boot splash/console takeover) opens the fresh vkms card
      # first and becomes its DRM master, niri then opens it without master, every atomic
      # test commit gets EACCES, smithay reports NoSupportedRendererFormat, and Virtual-1
      # never connects (2026-08-08 debugging; VT hops don't recover it because logind is
      # not managing master for that fd). Hot-inserting the module while niri runs makes
      # niri the FIRST opener of the new device = automatic DRM master, which is the
      # configuration the feature was built and verified against (vkms was inserted into
      # the running session by the rebuild that shipped it).
      config = lib.mkIf (config.my.desktop.environment == "niri") {
        systemd.services.vkms-late = {
          description = "Load vkms after the niri session (desktops parking output)";
          wantedBy = [ "graphical.target" ];
          after = [ "graphical.target" ];
          path = [
            pkgs.kmod
            pkgs.procps
          ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          script = ''
            for _ in $(seq 1 120); do
              if pgrep -x niri >/dev/null; then
                sleep 2 # let niri finish adding its real DRM devices first
                exec modprobe vkms
              fi
              sleep 1
            done
            # No niri session appeared within 2 minutes; load anyway so the module
            # is at least present (worst case equals the old early-load behavior).
            exec modprobe vkms
          '';
        };
      };
    };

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
          settings="$HOME/.config/noctalia/settings.json"

          # 1. Enable the plugin in plugins.json. Merge-only: preserve everything else,
          # and retry because Noctalia creates the file on first run.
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

          # 2. Disable the launcher's built-in global window rows in plain searches:
          # the plugin's desktop-scoped provider replaces them (handleSearch), and the
          # built-in ones would duplicate results and leak hidden-desktop windows into
          # every search. The global list stays reachable via ">win".
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if [ "$(jq -r '.appLauncher.enableWindowsSearch // false' "$settings" 2>/dev/null)" = "false" ]; then
                break
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '.appLauncher.enableWindowsSearch = false' "$settings" > "$tmp" 2>/dev/null; then
                mv "$tmp" "$settings"
                break
              fi
              rm -f "$tmp"
            fi
            sleep 1
          done

          # 3. Pin the desktop-name bar widget to center[0], just before the Workspace
          # pills, and ensure it appears nowhere else. Same idempotent merge shape as
          # the cheatsheet placement (niri-keybind-cheatsheet.nix).
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if jq -e '
                    def me: .id == "plugin:niri-desktops";
                    (.bar.widgets.center[0].id == "plugin:niri-desktops")
                    and ([.bar.widgets.left[]?, .bar.widgets.right[]?] | any(me) | not)
                    and ([.bar.widgets.center[]?] | map(select(me)) | length == 1)
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    def me: .id == "plugin:niri-desktops";
                    ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                       | map(select(me)) | .[0]) as $found
                    | ($found // {"id": "plugin:niri-desktops"}) as $w
                    | .bar.widgets.center = ([$w] + ((.bar.widgets.center // []) | map(select(me | not))))
                    | .bar.widgets.left   = ((.bar.widgets.left   // []) | map(select(me | not)))
                    | .bar.widgets.right  = ((.bar.widgets.right  // []) | map(select(me | not)))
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
        # Drop-in plugin, symlinked to the working tree so plugin edits are live on the
        # next Noctalia restart (out-of-store, README.md §6.3). Linked per FILE, not as a
        # directory: Noctalia persists plugin state to <pluginDir>/settings.json, so the
        # directory itself must stay a real writable dir (a dir symlink made that write
        # fail silently and the plugin lost activeDesktop/membership on every restart).
        xdg.configFile."noctalia/plugins/niri-desktops/manifest.json".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/niri-desktops/plugin/manifest.json";
        xdg.configFile."noctalia/plugins/niri-desktops/Main.qml".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/niri-desktops/plugin/Main.qml";
        xdg.configFile."noctalia/plugins/niri-desktops/BarWidget.qml".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/niri-desktops/plugin/BarWidget.qml";
        xdg.configFile."noctalia/plugins/niri-desktops/DesktopWindowsProvider.qml".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/niri-desktops/plugin/DesktopWindowsProvider.qml";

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
