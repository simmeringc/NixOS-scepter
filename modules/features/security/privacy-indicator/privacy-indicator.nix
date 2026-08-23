# Privacy indicator (endpoint security plan Part 1, Layer 4): the OverSight port, a
# macOS-style mic/camera/screen privacy dot in the Noctalia bar. Three pieces:
#
#   - `privacy-status`, a backend that reports which apps are capturing the mic, the
#     camera, or the screen. Detection is here (testable) not in QML: mic = a PipeWire
#     Stream/Input/Audio node in state "running" (the always-on RNNoise denoise plumbing
#     is filtered out); camera = a process holding a /dev/video* fd open; screen = a
#     portal screencast plus the direct wlr-screencopy clients the portal never sees
#     (added 2026-08-23, reasoning at the screen block below). Emits one line of JSON.
#
#     What the screen half does NOT catch, stated plainly because a privacy light that
#     is silently partial is worse than none: a NOVEL wlr-screencopy client, i.e. one
#     that is neither a named recorder below nor the portal. Nothing on Wayland lets an
#     unprivileged observer enumerate who bound screencopy, so name matching is the
#     ceiling here. The structural fix is a Wayland security context, which takes
#     screencopy away from a wrapped client entirely rather than reporting on it, and it
#     is S4 in subsystems/security/plans/2026-08-16_app-sandboxing-plan.md.
#   - the Noctalia plugin (plugin/ beside this file), out-of-store symlinked so QML edits
#     go live on shell restart, same as niri-desktops. Main.qml polls
#     the backend; BarWidget.qml is the dot; a detail popup opens on click.
#   - a login oneshot enabling the plugin and pinning its bar widget, the same idempotent
#     jq-merge shape as the niri-desktops/cheatsheet oneshots.
#
# Cross-layer and gated to niri like the other Noctalia pieces.
#
# The plugin id is `sc-privacy-dot`, prefixed on purpose, and this is the module that
# learned why. Plugin ids are a FLAT GLOBAL namespace shared with Noctalia's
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

          # Screen: TWO protocol paths reach the framebuffer on niri, and only one of
          # them appears in the compositor's own accounting, so both are checked.
          #
          # Path 1 is the portal/PipeWire screencast (a browser tab share, Zoom, Discord,
          # OBS through the portal). niri brokers those itself, so `niri msg casts` is
          # authoritative for them.
          #
          # Path 2 is a direct wlr-screencopy client, which never touches the portal and
          # therefore never appears in `casts`. VERIFIED 2026-08-23 against a live
          # Moonlight session: sunshine capturing this desktop at 6.2% CPU with a
          # hardware encode session open and 1.2 MB/s of video on the wire, while
          # `niri msg casts` printed "No screencasts." A screen dot built on the portal
          # alone would have stayed dark through the entire stream, which is the exact
          # failure a privacy light must not have.
          screen_apps=()

          # Path 1. Counted, not named: no portal cast was running to verify the cast
          # object's field layout against, so this does not guess at a shape. The dot
          # lighting is the signal; the program name is a nicety and is left generic
          # rather than risked on an unverified field.
          # Path 1. Compared as a string against the empty array rather than parsed,
          # because a jq plus a tr to read one number would cost two more execs than the
          # whole check is worth (exec budget note below). niri emits exactly [] for no
          # casts, verified live. Counted, not named: no portal cast was running to
          # verify the cast object's field layout against, so this does not guess at a
          # field name that may not exist. The dot lighting is the signal; the program
          # name is a nicety, and a wrong guess would print a wrong one.
          if command -v niri >/dev/null 2>&1; then
            casts_json="$(niri msg -j casts 2>/dev/null || echo "[]")"
            if [ -n "$casts_json" ] && [ "$casts_json" != "[]" ]; then
              screen_apps+=("Screencast")
            fi
          fi

          # Path 2, in ONE pass over /proc with the read builtin and zero forks.
          #
          # The obvious spelling is a pgrep per tool, and it was written that way first;
          # it cost six execs per poll. This backend runs every 2s and every exec it
          # spends is an audit record, and auditd's retention on this box is a PROCESS
          # budget rather than a duration (security/auditd.nix), so the loop below buys
          # back flight-recorder history that the pgrep version was burning. Same reason
          # the camera scan above is one find rather than a readlink per descriptor.
          #
          # Matched on comm with an optional leading dot: Nix wraps binaries and comm is
          # capped at 15 characters, so sunshine appears as `.sunshine-wrapp` and a bare
          # `pgrep -x sunshine` matches NOTHING here. `pgrep -f` is not the fix either -
          # that pattern matches this scanner's own command line, and it did, reporting
          # two phantom PIDs that were the grep seeing itself. Both traps were hit live
          # while writing this.
          sunshine_up=""
          for commfile in /proc/[0-9]*/comm; do
            read -r comm <"$commfile" 2>/dev/null || continue
            case "$comm" in
              # Recorders that exist only while recording, so presence IS capture.
              wf-recorder | .wf-recorder* | wl-screenrec | .wl-screenrec* | kooha | .kooha* | obs | .obs* | gpu-screen-rec* | .gpu-screen-re*)
                screen_apps+=("$comm")
                ;;
              sunshine | .sunshine-wrapp*)
                sunshine_up=1
                ;;
            esac
          done

          # Remote-desktop daemons run continuously and capture only while a client is
          # connected, so presence alone would pin the dot on permanently and train the
          # eye to ignore it, which is the one failure a privacy light cannot afford. The
          # discriminator is a live hardware encode session: 1 while streaming, 0 while
          # sunshine sits idle waiting for a client. Guarded on nvidia-smi so a
          # non-NVIDIA host degrades to "not detected" rather than erroring, and only
          # reached when sunshine is actually up, so an idle box never pays for it.
          #
          # The session count is GPU-wide, not per-process, so an NVENC video export
          # running while sunshine happens to be idle reads as a false positive. Accepted
          # deliberately, because the two alternatives are worse: keying on the daemon
          # being up lights the dot permanently, and dropping the path entirely leaves the
          # one screen-capture service actually installed on this box unreported. A
          # per-process fix wants nvidia-smi accounting mode, which is not enabled here.
          if [ -n "$sunshine_up" ] && command -v nvidia-smi >/dev/null 2>&1; then
            sessions="$(nvidia-smi --query-gpu=encoder.stats.sessionCount --format=csv,noheader 2>/dev/null || true)"
            case "$sessions" in
              *[1-9]*) screen_apps+=("sunshine") ;;
            esac
          fi

          screen_json="$(printf '%s\n' "''${screen_apps[@]:-}" | jq -Rsc 'split("\n")|map(select(length>0))|unique|{active:(length>0),apps:.}')"

          jq -cn --argjson mic "$mic_json" --argjson cam "$cam_json" --argjson screen "$screen_json" \
            '{mic:$mic,cam:$cam,screen:$screen}'
        '';
      };
    in
    {
      options.my.security.privacyIndicator.enable =
        lib.mkEnableOption "Noctalia mic/camera/screen privacy dot (OverSight port; niri only)";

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
            # dot leftmost of the right cluster on every login. backup-status does no
            # [0]-pinning of its own (it belongs to the QML apps group,
            # noctalia-apps-group/), so the chain is just this unit; the entries
            # stay because ordering-only deps are free and a missing unit is simply
            # skipped.
            After = [
              "noctalia-shell.service"
              "noctalia-security-manager.service"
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
