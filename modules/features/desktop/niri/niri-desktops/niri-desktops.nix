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
# live there, so the real monitor only ever shows the active desktop. Loaded late by the
# vkms-late oneshot below (see its comment for the born-dead history), nixos class below.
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
      # HISTORY CORRECTION (2026-08-09). This unit's original comments blamed load
      # timing ("born dead" unless inserted into a settled session; 60s settle as
      # empirical margin). Journal archaeology across boots -16..0 refuted that:
      # Virtual-1 bring-up success tracked WHICH GPU niri rendered on, never timing.
      # niri's primary-GPU pick races nvidia-drm module load at boot; on NVIDIA-render
      # boots (renderD129) every connect attempt failed with NoSupportedRendererFormat
      # (100+ attempts across 5 boots, zero successes; NVIDIA EGL shares no format
      # with vkms's linear-only planes), while the one AMD-render boot (renderD128,
      # where the feature was built and verified) connected first try. The EACCES
      # noise was gamma property writes on the not-yet-connected vkms card, harmless.
      # config.kdl now pins render-drm-device to the AMD iGPU, which makes vkms
      # bring-up deterministic; that pin is the actual fix.
      #
      # The wait-for-niri + 60s settle below is kept for now so the first reboot
      # after the pin tests exactly one variable. It is almost certainly removable
      # (likely even boot.kernelModules early load works on AMD-render boots); once a
      # couple of pinned reboots come up parked, shorten or drop it.
      #
      # Still true: a failed bring-up is unrecoverable in-session. niri keeps the
      # card's fd open (refcount pins the module, rmmod impossible) and `niri msg
      # output Virtual-1 off`/`on` does not retry compositor creation with a live
      # renderer change; only a niri restart re-runs the pick. The plugin runs in
      # soft mode until the output appears: all lanes visible, switching just scrolls.
      config = lib.mkIf (config.my.desktop.environment == "niri") {
        # The overview Tab grab (plugin/Main.qml) holds exclusive keyboard focus for
        # exactly the overview's lifetime, and stock niri draws the entire layout
        # inactive whenever a layer surface has keyboard focus — so the focused
        # window's ring rendered in the inactive grey for the whole overview.
        # Source-only patch, same shape as srgb-clamp/: layer-shell focus keeps the
        # layout active while the overview is open, mirroring niri's own
        # KeyboardFocus::Overview arm (rationale there: no confusion, and here the
        # layer surface is an invisible 1x1 overlay). Applies at the next
        # switch + niri session restart.
        nixpkgs.overlays = [
          (final: prev: {
            niri = prev.niri.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./niri-overview-ring.patch ];
            });
          })
        ];

        systemd.services.vkms-late = {
          description = "Load vkms once the niri session settles (desktops parking output)";
          wantedBy = [ "graphical.target" ];
          after = [ "graphical.target" ];
          path = [
            pkgs.kmod
            pkgs.procps
            pkgs.coreutils
          ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            # Worst case is 120s of niri wait + 60s settle + 20s verify; the 90s
            # default would kill the unit mid-wait.
            TimeoutStartSec = "5min";
          };
          script = ''
            for _ in $(seq 1 120); do
              if pgrep -x niri >/dev/null; then
                sleep 60
                break
              fi
              sleep 1
            done
            # No niri after 2 minutes still loads the module: worst case equals the
            # old early-load behavior, and a later niri may still pick it up.
            modprobe vkms
            # Observability only. No retry is possible once niri has opened the card
            # (see comment above), so just say plainly which way the boot went.
            for _ in $(seq 1 20); do
              for f in /sys/class/drm/card*-Virtual-1/enabled; do
                if [ -e "$f" ] && [ "$(cat "$f")" = "enabled" ]; then
                  echo "vkms parking output up: $f"
                  exit 0
                fi
              done
              sleep 1
            done
            echo "vkms parking output born dead: Virtual-1 never enabled; desktops run in soft mode this session"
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

          # 3. Pin the desktop-name bar widget to left[0], the far-left start of the
          # bar, just ahead of the Workspace pills that follow it (moved from
          # center[0] on 08-09-26: desktops + workspaces now open the bar on the
          # left). Same idempotent merge shape as the cheatsheet placement
          # (niri-keybind-cheatsheet.nix).
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if jq -e '
                    def me: .id == "plugin:niri-desktops";
                    (.bar.widgets.left[0].id == "plugin:niri-desktops")
                    and ([.bar.widgets.center[]?, .bar.widgets.right[]?] | any(me) | not)
                    and ([.bar.widgets.left[]?] | map(select(me)) | length == 1)
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    def me: .id == "plugin:niri-desktops";
                    ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                       | map(select(me)) | .[0]) as $found
                    | ($found // {"id": "plugin:niri-desktops"}) as $w
                    | .bar.widgets.left   = ([$w] + ((.bar.widgets.left   // []) | map(select(me | not))))
                    | .bar.widgets.center = ((.bar.widgets.center // []) | map(select(me | not)))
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
