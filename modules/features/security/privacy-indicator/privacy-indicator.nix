# Privacy indicator (endpoint security plan Part 1, Layer 4): the OverSight port, a
# macOS-style mic/camera privacy dot in the Noctalia bar. Three pieces:
#
#   - `privacy-status`, a backend that reports which apps are capturing the mic/camera.
#     Detection is here (testable) not in QML: mic = a PipeWire Stream/Input/Audio node
#     in state "running" (the always-on RNNoise denoise plumbing is filtered out);
#     camera = a process holding a /dev/video* fd open. Emits one line of JSON.
#   - the Noctalia plugin (plugin/ beside this file), out-of-store symlinked so QML edits
#     go live on shell restart (README.md §6.3), same as niri-desktops. Main.qml polls
#     the backend; BarWidget.qml is the dot; a detail popup opens on click.
#   - a login oneshot enabling the plugin and pinning its bar widget, the same idempotent
#     jq-merge shape as the niri-desktops/cheatsheet oneshots.
#
# Cross-layer (README.md §5.3) and gated to niri like the other Noctalia pieces.
#
# The plugin id is `sc-privacy-dot`, prefixed on purpose, and this is the module that
# learned why (2026-08-10). Plugin ids are a FLAT GLOBAL namespace shared with Noctalia's
# registry: this plugin shipped as `privacy-indicator`, the official registry has a
# plugin of the same id, and Noctalia matched them, badged mine "Official" and offered
# an Update that would have installed the Noctalia Team's plugin over it. Worse, once
# home-manager vacated the old directory, the shell re-fetched their copy into it
# unasked. Every plugin here is `sc-`-prefixed now so nothing upstream publishes can
# ever claim one of these ids. Display names stay human: `id` and `name` are separate
# manifest fields and the plugin list renders `name`, so the prefix is invisible.
# Renamed to "Privacy Dot" at the same time, since upstream owns the obvious name.
{
  # NixOS side: declare the option and install the backend SYSTEM-wide. System-wide, not
  # home.packages, on purpose: the Noctalia bar runs as a systemd user service, whose PATH
  # includes /run/current-system/sw/bin (where system packages land, and how the sibling
  # niri-desktops plugin resolves `niri`) but not necessarily the per-user HM profile. So
  # `privacy-status` must be a system package for the plugin's `sh -c privacy-status` to
  # resolve.
  flake.modules.nixos.privacy-indicator =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.security.privacyIndicator;
      onNiri = config.my.desktop.environment == "niri";

      # Backend: emit {mic:{active,apps},cam:{active,apps}} as one JSON line. Verified
      # against a live capture (idle -> inactive, recording -> active with the app name).
      privacyStatus = pkgs.writeShellApplication {
        name = "privacy-status";
        runtimeInputs = [
          pkgs.pipewire # pw-dump
          pkgs.jq
          pkgs.coreutils
          pkgs.findutils # find, for the camera fd scan
        ];
        text = ''
          # Mic: any Stream/Input/Audio node in state "running" is an active capture.
          # Exclude the RNNoise denoise filter-chain's own capture (infrastructure that
          # runs whenever something consumes the denoised source, not an app itself).
          mic_json="$(pw-dump 2>/dev/null | jq -c '
            [ .[]
              | select(.type=="PipeWire:Interface:Node")
              | select(.info.props["media.class"]=="Stream/Input/Audio")
              | select(.info.state=="running")
              | { node: .info.props["node.name"],
                  name: (.info.props["application.name"] // .info.props["media.name"] // .info.props["node.name"]) }
            ]
            | { running: length,
                apps: ( [ .[] | select(.node != "capture.rnnoise_source") | .name ] | unique ) }
            | { active: (.running > 0),
                apps: ( if (.running > 0 and (.apps|length)==0) then ["Microphone"] else .apps end ) }
          ' 2>/dev/null || echo '{"active":false,"apps":[]}')"

          # Camera: any process holding a /dev/video* fd open. Same-uid processes are
          # visible without root; comm gives the friendly name.
          #
          # ONE find does the whole /proc walk and matches the symlink target itself.
          # Never fork per descriptor here. The readlink-per-fd shape this replaces
          # spawned a process for every open fd on the machine (~5,000 on this box) on
          # every call, and this backend is called on every PipeWire graph change; it
          # was free only because /dev/video* matched nothing, so the first webcam
          # plugged in would have turned the privacy dot into a fork bomb. Deliberately
          # no nullglob: if the pid glob ever failed to match, find would fall back to
          # walking the working directory, whereas the literal path just errors out.
          # find also exits non-zero merely for being unable to read another user's fd
          # directory, which is normal and not a failure of the scan.
          cam_apps=()
          while IFS= read -r fd; do
            [ -n "$fd" ] || continue
            pid="''${fd#/proc/}"; pid="''${pid%%/*}"
            comm="$(cat "/proc/$pid/comm" 2>/dev/null || echo "?")"
            cam_apps+=("$comm")
          done < <(find /proc/[0-9]*/fd -lname '/dev/video*' 2>/dev/null || true)
          cam_json="$(printf '%s\n' "''${cam_apps[@]:-}" | jq -R . | jq -sc '[.[]|select(length>0)]|unique|{active:(length>0),apps:.}')"

          jq -cn --argjson mic "$mic_json" --argjson cam "$cam_json" '{mic:$mic,cam:$cam}'
        '';
      };
    in
    {
      options.my.security.privacyIndicator.enable =
        lib.mkEnableOption "Noctalia mic/camera privacy dot (OverSight port; niri only)";

      config = lib.mkIf (cfg.enable && onNiri) {
        environment.systemPackages = [ privacyStatus ];
      };
    };

  # Home Manager side: the plugin files (out-of-store symlinks) and the enable oneshot.
  flake.modules.homeManager.privacy-indicator =
    {
      osConfig,
      config,
      pkgs,
      lib,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";
      enabled = (osConfig.my.security.privacyIndicator.enable or false) && onNiri;

      pluginSrc = "${config.home.homeDirectory}/nixos/modules/features/security/privacy-indicator/plugin";

      # Enable the plugin in plugins.json and pin its bar widget once in the right
      # section. Idempotent merge, retried because Noctalia writes these files on first
      # run. Same shape as noctalia-enable-niri-desktops.
      enablePlugin = pkgs.writeShellApplication {
        name = "noctalia-enable-privacy-indicator";
        runtimeInputs = [
          pkgs.jq
          pkgs.coreutils
        ];
        text = ''
          plugins="$HOME/.config/noctalia/plugins.json"
          settings="$HOME/.config/noctalia/settings.json"

          # 1. Enable the plugin (merge-only, preserve everything else).
          for _ in $(seq 1 30); do
            if [ -f "$plugins" ]; then
              if [ "$(jq -r '.states["sc-privacy-dot"].enabled // false' "$plugins" 2>/dev/null)" != "true" ]; then
                tmp="$(mktemp "$plugins.XXXXXX")"
                if jq '.states["sc-privacy-dot"] = ((.states["sc-privacy-dot"] // {}) + {enabled: true})' "$plugins" > "$tmp" 2>/dev/null; then
                  mv "$tmp" "$plugins"
                else
                  rm -f "$tmp"
                fi
              fi
              break
            fi
            sleep 1
          done

          # 2. Pin the bar widget to right[0], exactly once, nowhere else.
          for _ in $(seq 1 30); do
            if [ -f "$settings" ]; then
              if jq -e '
                    def me: .id == "plugin:sc-privacy-dot";
                    (.bar.widgets.right[0].id == "plugin:sc-privacy-dot")
                    and ([.bar.widgets.left[]?, .bar.widgets.center[]?] | any(me) | not)
                    and ([.bar.widgets.right[]?] | map(select(me)) | length == 1)
                  ' "$settings" >/dev/null 2>&1; then
                exit 0
              fi
              tmp="$(mktemp "$settings.XXXXXX")"
              if jq '
                    def me: .id == "plugin:sc-privacy-dot";
                    ([.bar.widgets.left[]?, .bar.widgets.center[]?, .bar.widgets.right[]?]
                       | map(select(me)) | .[0]) as $found
                    | ($found // {"id": "plugin:sc-privacy-dot"}) as $w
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
      config = lib.mkIf enabled {
        # Out-of-store plugin symlinks (per file, so Noctalia can still write its own
        # settings.json into the plugin dir). Edits go live on the next shell restart.
        xdg.configFile."noctalia/plugins/sc-privacy-dot/manifest.json".source =
          config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/manifest.json";
        xdg.configFile."noctalia/plugins/sc-privacy-dot/Main.qml".source =
          config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/Main.qml";
        xdg.configFile."noctalia/plugins/sc-privacy-dot/BarWidget.qml".source =
          config.lib.file.mkOutOfStoreSymlink "${pluginSrc}/BarWidget.qml";

        systemd.user.services.noctalia-privacy-indicator = {
          Unit = {
            Description = "Enable the Noctalia privacy-indicator plugin (niri session)";
            PartOf = [ "noctalia-shell.service" ];
            # Deterministic bar order: this right[0] pin runs after the oneshots it
            # once chained with, so it lands last and wins, putting the mic/camera
            # dot leftmost of the right cluster on every login. backup-status stopped
            # [0]-pinning on 2026-08-18 when it joined the QML apps group
            # (noctalia-apps-group/), so the chain is now just this unit; the entries
            # stay because ordering-only deps are free and a missing unit is simply
            # skipped.
            After = [
              "noctalia-shell.service"
              "noctalia-airlock.service"
              "noctalia-backup-status.service"
            ];
            Requires = [ "noctalia-shell.service" ];
          };
          Install.WantedBy = [ "noctalia-shell.service" ];
          Service = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${enablePlugin}/bin/noctalia-enable-privacy-indicator";
          };
        };
      };
    };
}
