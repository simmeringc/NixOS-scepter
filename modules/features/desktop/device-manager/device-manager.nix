# Device Manager (subsystems/device-management/; displays in
# 2026-08-18_display-manager-design.md, sound/mic/bluetooth in
# 2026-08-19_device-manager-expansion.md): the session's peripherals. What you see
# (outputs, color, brightness, and how text is drawn: 2026-08-26_typography-page.md),
# what you hear (PipeWire sinks), what hears you (sources, the voxtype dictation stack),
# what connects wirelessly (BlueZ), and who else is watching (streams). The fifth
# Quickshell application.
#
# Three pieces, one concern, foldered together:
#   - device-manager.sh + main.sh, the CLI (beside this file): owns every read and
#     every action; the GUI is a face, not a brain. Installed SYSTEM-wide like the
#     other app CLIs, because the Noctalia bar (a systemd user service) resolves
#     /run/current-system/sw/bin.
#   - this module: the option, the declared display roles as
#     /etc/device-manager/config.json, the packaging, the plugin enablement.
#   - app/ and plugin/, the Quickshell window and the Noctalia bar capsule.
#
# The plugin id is `sc-`-prefixed: ids are a flat global namespace shared with
# Noctalia's registry, and an unprefixed one lets an upstream plugin of the same id
# claim it and offer an "update" that replaces this one. See privacy-indicator.nix.
{
  flake.modules.nixos.device-manager =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.desktop.deviceManager;

      deviceManager = pkgs.writeShellApplication {
        name = "device-manager";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
          pkgs.gawk
          pkgs.gnugrep
          pkgs.gnused
          pkgs.ddcutil # brightness/contrast over I2C (VCP 0x10/0x12, nothing else)
          pkgs.wireplumber # wpctl: the sinks/sources collector and every volume action
          pkgs.pipewire # pw-dump (lanes collector), pw-metadata (stream-repin), pw-loopback (duo)
          pkgs.bluez # bluetoothctl: the adapter/device collector and bt-* actions
          pkgs.procps # pgrep -x wlsunset/niri: which gamma engine holds the ramps, whose env to read
          pkgs.fontconfig # fc-match: what a font request actually resolves to (typography)
        ];
        # niri, systemctl, xdg-open, qs, privacy-status, voxtype, pavucontrol and
        # blueman-manager resolve from the ambient PATH on purpose: each belongs to
        # the running session or is installed by this module below (the launchers) or
        # by its own feature (voxtype, privacy-status), and the CLI degrades honestly
        # without them - collectors report "did not answer" rather than dying.
        # Composition order matters: collectors + actions first, then main.sh
        # (usage + dispatch, which must come last).
        text = builtins.readFile ./device-manager.sh + builtins.readFile ./main.sh;
      };
    in
    {
      options.my.desktop.deviceManager = {
        enable = lib.mkEnableOption "Device Manager (displays, sound, microphone, bluetooth, streaming - the fifth Quickshell app)";

        primary = lib.mkOption {
          type = lib.types.str;
          default = "DP-3";
          description = "The desk output; snap places other outputs against its right edge.";
        };

        roles = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = {
            "DP-3" = "primary";
            "DP-1" = "parking";
            "DP-2" = "stream";
            "HDMI-A-2" = "tv";
          };
          description = ''
            What each connector is for. An output not in this list renders as
            "unknown" and grades warn (design doc D6, the TV-hotplug case).
          '';
        };

        expectedModes = lib.mkOption {
          type = lib.types.attrsOf (lib.types.listOf lib.types.int);
          default = {
            "DP-2" = [
              3456
              2234
            ];
          };
          description = ''
            Modes a forced connector should be running. A connector at any other
            mode is flagged `fallback` - the missing-dummy-plug signal.
          '';
        };

        parking = lib.mkOption {
          type = lib.types.attrsOf (lib.types.listOf lib.types.int);
          default = {
            "DP-1" = [
              20000
              20000
            ];
            "DP-2" = [
              20000
              22000
            ];
          };
          description = "Far-corner coordinates `park` returns an output to, out of pointer reach.";
        };

        audioLanes = lib.mkOption {
          type = lib.types.attrsOf lib.types.str;
          default = {
            # Node names, not descriptions: wpctl's human strings move with driver
            # updates, the PipeWire node name is the stable key.
            #
            # The 5080's HDMI/DP pins produce ONE sink at a time and the suffix says
            # which pin (audio/hdmi-tv-sink.nix pins it to the TV's). Both are named
            # here because both are reachable: the plain name is what comes back when
            # the TV is off, and it was mislabelled the TV until 2026-08-26.
            "alsa_output.pci-0000_01_00.1.hdmi-stereo-extra1" = "TV speakers (HDMI)";
            "alsa_output.pci-0000_01_00.1.hdmi-stereo" = "Monitor speakers (LG, DP-3)";
            "alsa_output.pci-0000_10_00.6.analog-stereo" = "Headphones (rear jack)";
            "sink-sunshine-stereo" = "Moonlight stream (Mac)"; # exists only during a session
          };
          description = ''
            PipeWire sink node name -> human lane label, for the Sound page and the
            lanes collector. A sink not named here still lists, under its wpctl
            description; this is labeling, never filtering.
          '';
        };

        ddcDisplays = lib.mkOption {
          type = lib.types.listOf lib.types.str;
          default = [ "DP-3" ];
          description = ''
            Connectors that answer DDC. Only these are ever probed: a mute display
            costs seconds of I2C retries per attempt.

            Connectors, not bus numbers. This used to be an attrset pinning DP-3 to
            i2c bus 8; the NVIDIA driver later renumbered it to 9, and the tool went
            on confidently reading the VIZIO's mute bus and reporting the LG as a
            display that does not answer DDC. The CLI discovers the bus per session
            and re-discovers it when a read fails.
          '';
        };

        brightnessPresets = lib.mkOption {
          type = lib.types.listOf (lib.types.attrsOf lib.types.str);
          default = [
            {
              label = "warm-matched";
              value = "21";
              note = "80.2 cd/m2 base, 41.8 on glass under the warm layer -- the Mac exactly";
            }
            {
              label = "clean-matched";
              value = "16";
              note = "68.6 cd/m2, the no-warm-layer pair";
            }
          ];
          description = ''
            Named DDC brightness values with what they measured, offered as one click
            on the Brightness page. Re-measured 2026-08-26 and both moved down: the panel
            reads about 5% brighter at a given OSD value since it was set to Custom picture
            mode, so 21 and 18 had drifted above the luminances they were chosen to match.
            Re-derive with tools/measure-ladder.py in the colour-management subsystem.

            Deliberately NOT coupled to the warm layer: brightness and warmth are
            separate dials that happen to have been measured as a pair.
          '';
        };
      };

      config = lib.mkIf cfg.enable {
        environment.systemPackages = [
          deviceManager
          # The two canonical configurators the app launches (expansion doc D8).
          # Installed system-wide, not only in runtimeInputs, because the app tells
          # the operator to open them - the disk-manager Tools-page lesson: a tool in
          # runtimeInputs resolves for the script and for nobody else.
          pkgs.pavucontrol # the PipeWire mixer: per-app streams, ports, profiles, >100%
        ];

        # blueman the canonical way: the service ships the D-Bus machinery
        # blueman-manager needs, not just the binary.
        services.blueman.enable = true;

        # The declared display truth the CLI and app read, rendered at build so the
        # tool and the configuration cannot disagree. clampEnabled and warmLayer via
        # attrByPath so a host without the srgb-clamp or warm-layer module still
        # evaluates.
        #
        # The warm layer's constants are COPIED here rather than re-typed: warm-layer.nix
        # is where they are decided, this is only how the CLI learns them, so a retune
        # there moves the app's "measured" reference in the same rebuild.
        environment.etc."device-manager/config.json".text = builtins.toJSON {
          inherit (cfg)
            primary
            roles
            expectedModes
            parking
            audioLanes
            ddcDisplays
            brightnessPresets
            ;
          clampEnabled = lib.attrByPath [ "my" "desktop" "niri" "srgbClamp" "enable" ] false config;
          warmLayer =
            let
              w = lib.attrByPath [ "my" "desktop" "niri" "warmLayer" ] { } config;
            in
            {
              enabled = w.enable or false;
              red = w.red or "1.0000";
              green = w.green or "0.7013";
              blue = w.blue or "0.4337";
              nightTemp = w.nightTemp or "3144";
              outputDefaults = w.outputDefaults or { };
            };
        };
      };
    };

  flake.modules.homeManager.device-manager =
    {
      osConfig,
      config,
      pkgs,
      lib,
      ...
    }:
    let
      # Standard `or false` polarity for the standalone HM path.
      enabled = (osConfig.my.desktop.deviceManager.enable or false) && osConfig.my.roles.graphical;
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      pluginSrc = "${config.home.homeDirectory}/nixos/modules/features/desktop/device-manager/plugin";
      appSrc = "${config.home.homeDirectory}/nixos/modules/features/desktop/device-manager/app";

      # Enable the plugin and ensure its bar widget exists exactly once. Same
      # jq-merge oneshot shape as the security-manager/wslayout/nixos-manager plugins, and
      # PRESENCE-based: it inserts at right[0] only when the widget is absent
      # everywhere; noctalia-bar-order.nix owns the order and lifts it into the
      # applications group a moment later.
      enablePlugin = pkgs.writeShellApplication {
        name = "noctalia-enable-device-manager";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          plugins="$HOME/.config/noctalia/plugins.json"
          settings="$HOME/.config/noctalia/settings.json"

          # 1. Enable the plugin (merge-only; retried because Noctalia writes these
          # files on first run).
          for _ in $(seq 1 30); do
            if [ -f "$plugins" ]; then
              if [ "$(jq -r '.states["sc-device-manager"].enabled // false' "$plugins" 2>/dev/null)" != "true" ]; then
                tmp="$(mktemp "$plugins.XXXXXX")"
                if jq '.states["sc-device-manager"] = ((.states["sc-device-manager"] // {}) + {enabled: true})' "$plugins" > "$tmp" 2>/dev/null; then
                  mv "$tmp" "$plugins"
                else
                  rm -f "$tmp"
                fi
              fi
              break
            fi
            sleep 1
          done

          # 2. Ensure the widget is present exactly once in the right cluster; insert
          # at right[0] only when absent everywhere.
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if jq -e '
                    def me: .id == "plugin:sc-device-manager";
                    ([.bar.widgets.right[]?] | map(select(me)) | length == 1)
                    and ([.bar.widgets.left[]?, .bar.widgets.center[]?] | any(me) | not)
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    def me: .id == "plugin:sc-device-manager";
                    ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                       | map(select(me)) | .[0]) as $found
                    | ($found // {"id": "plugin:sc-device-manager"}) as $w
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
      config = lib.mkIf enabled (
        lib.mkMerge [
          {
            # The window: a standalone Quickshell instance over `device-manager
            # overview --json`, launched by `device-manager gui` or the desktop
            # entry. Whole-dir out-of-store symlink: nothing writes
            # into a quickshell config dir, so per-file links buy nothing. QML edits
            # go live on next launch, no rebuild.
            home.packages = [ pkgs.quickshell ];
            xdg.configFile."quickshell/device-manager".source = config.lib.file.mkOutOfStoreSymlink appSrc;
            xdg.desktopEntries.device-manager = {
              name = "Device Manager";
              genericName = "Display control panel";
              comment = "Outputs, placement, color, brightness, and the Moonlight stream";
              exec = "device-manager gui";
              terminal = false;
              categories = [
                "System"
                "Settings"
              ];
            };
          }

          (lib.mkIf onNiri {
            # The bar capsule: per-FILE out-of-store symlinks (the plugin dir must
            # stay writable for Noctalia), edits live on shell restart.
            xdg.configFile."noctalia/plugins/sc-device-manager/manifest.json".source =
              config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/manifest.json";
            xdg.configFile."noctalia/plugins/sc-device-manager/Main.qml".source =
              config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/Main.qml";
            xdg.configFile."noctalia/plugins/sc-device-manager/BarWidget.qml".source =
              config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/BarWidget.qml";

            systemd.user.services.noctalia-device-manager = {
              Unit = {
                Description = "Enable the Noctalia device-manager plugin (niri session)";
                PartOf = [ "noctalia-shell.service" ];
                After = [ "noctalia-shell.service" ];
                Requires = [ "noctalia-shell.service" ];
              };
              Install.WantedBy = [ "noctalia-shell.service" ];
              Service = {
                Type = "oneshot";
                RemainAfterExit = true;
                ExecStart = "${enablePlugin}/bin/noctalia-enable-device-manager";
              };
            };
          })
        ]
      );
    };
}
