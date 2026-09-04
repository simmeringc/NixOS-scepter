# Workspaces for niri: macOS-Spaces-style isolated groups of lanes, shipped as a
# first-party Noctalia plugin (plugin/ beside this file).
#
# Workspaces are RUNTIME state, marked by "desk:<label>" anchor lanes and held in the
# plugin's settings. Every niri start rebuilds the recorded workspaces and their lanes EMPTY
# (Main.qml, restoreForFreshSession): a restart cannot bring a window back, so the shape it
# lived in is the recovery, and refilling it is yours. Never declare an anchor in
# config.kdl: a declared lane resurrects on every config reload, which makes removing
# a workspace impossible.
#
# Hard isolation needs a second output, because niri's overview and lane binds are
# strictly per-output. The parking output is an unused connector on the render GPU
# (my.desktop.niri.parkingOutput) forced connected from the kernel cmdline below; it
# scans out to nothing, config.kdl parks it outside the reachable layout, and inactive
# workspaces' lanes live there, so the real monitor only ever shows the active workspace.
#
# plugin/ is an out-of-store symlink, so QML edits go live on the next
# Noctalia restart. A login oneshot jq-merges the plugin ON in plugins.json.
#
# Gated to niri; merges into homeManager.niri (plugin) and nixos.desktop (cmdline).
#
# The plugin id is `sc-`-prefixed: ids are a flat global namespace shared with
# Noctalia's registry, and an unprefixed one lets an upstream plugin of the same id
# claim it and offer an "update" that replaces this one. See privacy-indicator.nix.
{
  flake.modules.nixos.desktop =
    {
      config,
      lib,
      ...
    }:
    {
      # The parking display for hidden workspaces: an unused connector on the RTX 5080
      # forced connected at boot. A vkms virtual output cannot do this job with
      # rendering on the NVIDIA card (subsystems/window-management/2026-08-17_nvidia-primary-
      # render-plan.md): NVIDIA's EGL shares no buffer format with vkms's linear-only
      # planes (NoSupportedRendererFormat), but it feeds its own card's connectors
      # natively, so the parking output now lives where the renderer lives.
      #
      # Everything the vkms path needed is gone with it: no module load ordered after
      # niri, no vkms-late unit, no ~95s cold-boot soft-mode window, and no
      # unrecoverable born-dead session. The forced connector exists from boot, and a
      # connector forced on at runtime hotplugs into a live niri cleanly (proven via
      # sysfs), so there is no ordering to defend at all. nvidia-drm
      # honors the DRM-core force and, with no EDID, offers 1024x768 as the top mode,
      # the same geometry vkms parked at.
      config = lib.mkIf (config.my.desktop.environment == "niri") {
        # 'e' = force the connector connected+enabled with this mode regardless of
        # detection. The name is unambiguous cmdline-wide: the iGPU exposes no DP
        # connectors. A real monitor plugged into this physical port still gets its
        # EDID read; it would just come up parked at 20000,20000 (config.kdl), so use
        # the card's other ports instead — though all four are taken: DP-3 the LG,
        # HDMI-A-2 the TV, DP-2 the Sunshine stream plug behind its DP-to-HDMI adapter.
        #
        # The force also sets the boot console's size, and the second line below is
        # the compensation. nvidia-drm's fbdev sizes the text console to the
        # smallest lit head (surface = per-axis max, console grid = per-axis min,
        # drawn 1:1 top-left; measured 2026-08-22), so forcing 1024x768 pins the
        # console at 1024x768 no matter what the real monitor runs: a corner island
        # on the 4K panel, with the tuigreet login box centered inside it. The floor
        # cannot rise, because a sinkless connector has no EDID, nvidia-drm offers
        # it nothing above 1024x768, and it rejects every injected mode
        # (network/sunshine.nix). So the primary boots at the floor instead: a hint
        # (no force flag) naming a mode the LG's EDID really offers (the 1024x768@60
        # established timing), scanned out at 1024x768 and upscaled full-screen by
        # the panel's scaler, the same ride the 800x600 boot menu takes. niri
        # re-modes every output at session start, so this governs only boot,
        # tuigreet, and bare VTs. One mode value on purpose: if the parking mode
        # ever changes, change both lines together.
        # Record: subsystems/typography/2026-08-18_boot-menu-readability.md.
        boot.kernelParams = [
          "video=${config.my.desktop.niri.parkingOutput}:1024x768@60e"
          "video=${config.my.desktop.deviceManager.primary}:1024x768@60"
        ];

        # The overview Tab grab (plugin/Main.qml) holds exclusive keyboard focus for
        # exactly the overview's lifetime, and stock niri draws the entire layout
        # inactive whenever a layer surface has keyboard focus — so the focused
        # window's ring rendered in the inactive grey for the whole overview.
        # Source-only patch, same shape as srgb-clamp/: layer-shell focus keeps the
        # layout active while the overview is open, mirroring niri's own
        # KeyboardFocus::Overview arm (rationale there: no confusion, and here the
        # layer surface is an invisible 1x1 overlay). Applies at the next
        # switch + niri session restart.
        #
        # niri-desktop-slide.patch: workspace switches slide horizontally with the
        # same spring the vertical lane switch uses. Stock niri renders a desktop
        # swap (lanes relocated between this monitor and the parking output) as a
        # hard cut; the patch extends do-screen-transition with slide="left|right"
        # and output= so switchToIndex can freeze the desktop portion of the frame
        # and slide it out while the live, already-swapped desktop slides in under
        # the untouched bar. Direction follows pill order; an unknown output is a
        # no-op. Its hunks are kept clear of every other niri patch's regions
        # (verified against hide-spare-lane at fuzz 0 in both orders), so overlay
        # order does not matter. On a running unpatched niri the extra properties
        # are ignored (serde tolerates unknown fields) and the action degrades to
        # the stock 500ms crossfade until relog.
        nixpkgs.overlays = [
          (final: prev: {
            niri = prev.niri.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [
                ./niri-overview-ring.patch
                ./niri-desktop-slide.patch
              ];
            });
          })
        ];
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
              if [ "$(jq -r '.states["sc-niri-desktops"].enabled // false' "$plugins" 2>/dev/null)" != "true" ]; then
                tmp="$(mktemp "$plugins.XXXXXX")"
                if jq '.states["sc-niri-desktops"] = ((.states["sc-niri-desktops"] // {}) + {enabled: true})' "$plugins" > "$tmp" 2>/dev/null; then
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
          # built-in ones would duplicate results and leak hidden-workspace windows into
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
          # bar, just ahead of the Lane pills that follow it. Same idempotent
          # merge shape as the cheatsheet placement (noctalia-keybind-cheatsheet.nix).
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if jq -e '
                    def me: .id == "plugin:sc-niri-desktops";
                    (.bar.widgets.left[0].id == "plugin:sc-niri-desktops")
                    and ([.bar.widgets.center[]?, .bar.widgets.right[]?] | any(me) | not)
                    and ([.bar.widgets.left[]?] | map(select(me)) | length == 1)
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    def me: .id == "plugin:sc-niri-desktops";
                    ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                       | map(select(me)) | .[0]) as $found
                    | ($found // {"id": "plugin:sc-niri-desktops"}) as $w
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
        # The plugin's quit prompts spawn `notify-send` by bare name (Main.qml,
        # quitNotify), and nothing else puts libnotify on the session PATH — the capture
        # scripts carry it only inside their runtimeInputs. Without this the spawn fails
        # silently and quit confirmations show nothing at all.
        home.packages = [ pkgs.libnotify ];

        # Drop-in plugin, symlinked to the working tree so plugin edits are live on the
        # next Noctalia restart (out-of-store). Linked per FILE, not as a
        # directory: Noctalia persists plugin state to <pluginDir>/settings.json, so the
        # directory itself must stay a real writable dir (a dir symlink made that write
        # fail silently and the plugin lost activeDesktop/membership on every restart).
        xdg.configFile."noctalia/plugins/sc-niri-desktops/manifest.json".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/niri-desktops/plugin/manifest.json";
        xdg.configFile."noctalia/plugins/sc-niri-desktops/Main.qml".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/niri-desktops/plugin/Main.qml";
        xdg.configFile."noctalia/plugins/sc-niri-desktops/BarWidget.qml".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/niri-desktops/plugin/BarWidget.qml";
        xdg.configFile."noctalia/plugins/sc-niri-desktops/DesktopWindowsProvider.qml".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/niri-desktops/plugin/DesktopWindowsProvider.qml";

        # Login oneshot bound to noctalia-shell (same shape as noctalia-cheatsheet in
        # noctalia-keybind-cheatsheet.nix): runs once the shell is up, re-runs on restart.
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
