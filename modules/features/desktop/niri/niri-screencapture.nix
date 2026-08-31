# CleanShot-X-style screenshot / screen-capture stack for the niri session, bound to the Caps
# (Hyper) key 1-6 in config.kdl. Caps = Ctrl+Alt+Shift+Super (input/caps-hyper.nix), so the
# binds are Mod+Ctrl+Alt+Shift+<n>.
#
# macOS ships one unified app (CleanShot X). Wayland deliberately forbids any single app from
# grabbing the whole screen (a privacy boundary), so the same capability is assembled from small
# single-purpose tools piped together. This module ships those tools and wraps each pipeline as a
# self-contained script, so config.kdl can call them by bare name with no nested-quote escaping in
# KDL. The keybinds live in config.kdl; this file owns the tools + scripts.
#
# The six capture actions (script -> Caps binding -> behavior). Ladder order:
# region shots lead (clipboard, editor), OCR beside them, whole targets to the editor
# (window, screen), 6 records.
#   shot-region-copy  Caps+1  region select -> PNG straight to the clipboard, no editor.
#   shot-region-edit  Caps+2  region select -> satty annotation editor; Enter saves to disk and
#                             exits, the clipboard is left untouched.
#   shot-ocr          Caps+3  region select -> OCR (tesseract) -> recognized text to clipboard.
#   shot-window-edit  Caps+4  click a window -> satty editor; the clipboard also ends up with
#                             the raw shot, because niri sets it and it is the transport.
#   shot-screen-edit  Caps+5  whole screen -> satty editor; Enter saves to disk, no clipboard.
#   screenrec-toggle  Caps+6  start/stop screen recording (gpu-screen-recorder, NVENC).
#
# The pipeline tools:
#   grim     capture raw pixels from the compositor.
#   slurp    interactive drag-to-select region (grim -g "$(slurp)").
#   satty    annotation editor (arrows, boxes, blur, text): the CleanShot-like part.
#   tesseract  OCR.
#   gpu-screen-recorder  video via NVENC through the xdg-desktop-portal screencast source
#            (programs.niri wires the portals); kooha is the simple GUI recorder (no keybind,
#            launch from Mod+Space).
#   wl-copy  (wl-clipboard, also provided by niri-clipboard.nix) puts results on the Wayland
#            clipboard. Re-listed as a script runtimeInput so each script is self-contained and
#            does not depend on module load order.
#
# Saved screenshots and recordings both land in ~/inbox, kooha's included.
#
# Gated on the niri desktop (inert under gnome/plasma, which have their own tooling); the osConfig
# read uses an `or` default for the standalone Home Manager path, matching the
# other niri session modules.
{
  flake.modules.homeManager.niri =
    {
      config,
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      # Save location, one for every capture this module makes. The scripts mkdir it because
      # neither grim, satty, nor gpu-screen-recorder creates parents. A literal shell string
      # ($HOME expands at runtime), not a Nix path.
      #
      # ~/inbox, not ~/Pictures/Screenshots and ~/Videos: it is the one place on this machine
      # for things that still need sorting, and it already collects browser downloads
      # (browsers/brave.nix) and yt-dlp output (media/yt-dlp.nix). A capture is nearly always
      # about to be pasted or uploaded somewhere and then dropped, so it belongs with them
      # rather than in a permanent library; the few worth keeping get moved out by hand.
      #
      # Keep in step with two things outside this file: `screenshot-path` in config.kdl, where
      # Caps+4's compositor-side copy lands, and kooha's saving-location below.
      #
      # Two bindings for one path, kept separate because shots and recordings are the kind of
      # thing that gets split again later; the shot- and rec- filename prefixes are what tell
      # them apart while they share a directory.
      shotDir = "$HOME/inbox";
      recDir = "$HOME/inbox";

      # The same directory for kooha, which has no shell string to expand: gsettings wants an
      # absolute path, taken from Home Manager rather than spelled out so it does not carry a
      # username.
      #
      # saving-location is a GVariant BYTESTRING (gsettings type `ay`, how glib types a
      # filename), and Home Manager's gvariant helpers stop at mkString. A bare Nix string
      # would be written as type `s`, which is neither a build error nor a visible one:
      # GSettings refuses the mismatched type on read and falls back to the default, so kooha
      # would keep saving to ~/Videos with nothing saying why. So the path is spelled out as
      # the array of bytes the type actually is.
      #
      # THE TRAILING 0 IS THE WHOLE THING. A bytestring is nul-terminated; glib's
      # g_variant_get_bytestring hands back an empty string for an array that does not end in
      # one, which is the same silent fallback by another route.
      #
      # Verify after a switch with `dconf read /io/github/seadve/Kooha/saving-location`: it
      # prints `b'/home/simmeringc/inbox'` when the value is a well-formed bytestring, and a
      # bare `[byte ...]` list when the terminator is missing.
      koohaDir = "${config.home.homeDirectory}/inbox";
      koohaSavingLocation = lib.hm.gvariant.mkArray lib.hm.gvariant.type.uchar (
        map (c: lib.hm.gvariant.mkUchar (lib.strings.charToInt c)) (lib.stringToCharacters koohaDir)
        ++ [ (lib.hm.gvariant.mkUchar 0) ]
      );

      # Caps+1: region -> clipboard, no editor. wl-copy needs an explicit image MIME type or it
      # would offer grim's PNG bytes as text and paste targets would not treat it as an image. A
      # cancelled selection (Escape) exits cleanly before anything is captured.
      shotRegionCopy = pkgs.writeShellApplication {
        name = "shot-region-copy";
        runtimeInputs = [
          pkgs.grim
          pkgs.slurp
          pkgs.wl-clipboard
          pkgs.libnotify
        ];
        text = ''
          region=$(slurp -d) || exit 0
          grim -g "$region" - | wl-copy --type image/png
          notify-send "Screenshot" "Region copied to clipboard" || true
        '';
      };

      # Caps+3: region -> OCR -> text to clipboard (CleanShot's text-recognition). tesseract reads
      # the PNG on stdin and writes plain text on stdout.
      shotOcr = pkgs.writeShellApplication {
        name = "shot-ocr";
        runtimeInputs = [
          pkgs.grim
          pkgs.slurp
          pkgs.tesseract
          pkgs.wl-clipboard
          pkgs.libnotify
        ];
        text = ''
          region=$(slurp) || exit 0
          grim -g "$region" - | tesseract - - | wl-copy
          notify-send "OCR" "Recognized text copied to clipboard" || true
        '';
      };

      # Caps+2: region -> satty editor -> save to disk, no clipboard. --actions-on-enter
      # save-to-file makes Enter write the file (never the clipboard) and --early-exit=save closes
      # satty once saved. No --copy-command is set, so nothing auto-copies; satty's manual copy
      # button still works (wl-clipboard is on PATH) if you ever want it.
      #
      # Every step announces itself (by request): a cue when the region is
      # captured (the gap between slurp closing and satty's window is otherwise silent),
      # then a saved-or-discarded outcome when satty exits. The discard notice exists
      # because closing satty without Enter is otherwise silent and reads as the hotkey
      # being broken. grim lands in a temp file so the cue can fire while satty starts
      # instead of after it exits.
      shotRegionEdit = pkgs.writeShellApplication {
        name = "shot-region-edit";
        runtimeInputs = [
          pkgs.grim
          pkgs.slurp
          pkgs.satty
          pkgs.wl-clipboard
          pkgs.libnotify
          pkgs.coreutils
        ];
        text = ''
          mkdir -p "${shotDir}"
          region=$(slurp -d) || exit 0
          outfile="${shotDir}/shot-$(date +%Y%m%d-%H%M%S).png"
          tmpfile="${shotDir}/.shot-tmp-$$.png"
          trap 'rm -f "$tmpfile"' EXIT
          grim -g "$region" "$tmpfile"
          notify-send -t 2000 "Screenshot" "Region captured, opening editor" || true
          satty --filename "$tmpfile" \
              --output-filename "$outfile" \
              --actions-on-enter save-to-file --early-exit=save
          if [ -f "$outfile" ]; then
            notify-send "Screenshot" "Saved $(basename "$outfile")" || true
          else
            notify-send "Screenshot" "Discarded, nothing saved" || true
          fi
        '';
      };

      # Caps+5: whole screen -> satty editor -> save to disk, no clipboard. Same
      # save-not-copy behavior as Caps+2.
      #
      # "Whole screen" is the FOCUSED OUTPUT, asked of niri, never bare `grim -`: with no
      # -g grim composites the entire layout, and this layout parks DP-1/DP-2 (workspaces
      # parking, Sunshine) at 20000+. The resulting ~22000x22500 canvas made grim
      # segfault outright (exit 139), which presents as Caps+4 doing
      # nothing. niri is deliberately not in runtimeInputs: the script only runs inside
      # a niri session, and the session's own binary from PATH is the one whose IPC
      # socket is guaranteed to match.
      shotScreenEdit = pkgs.writeShellApplication {
        name = "shot-screen-edit";
        runtimeInputs = [
          pkgs.grim
          pkgs.satty
          pkgs.wl-clipboard
          pkgs.jq
          pkgs.libnotify
          pkgs.coreutils
        ];
        text = ''
          mkdir -p "${shotDir}"
          out=$(niri msg --json focused-output | jq -r '.name')
          # Activation cue: the region flows get one for free (slurp dims the screen),
          # but here nothing is visible between the keypress and satty's window, so the
          # press would feel dead for satty's startup time. Sent after grim so it never
          # ends up in the shot.
          outfile="${shotDir}/shot-$(date +%Y%m%d-%H%M%S).png"
          tmpfile="${shotDir}/.shot-tmp-$$.png"
          trap 'rm -f "$tmpfile"' EXIT
          grim -o "$out" "$tmpfile"
          notify-send -t 2000 "Screenshot" "Captured $out, opening editor" || true
          satty --filename "$tmpfile" \
              --output-filename "$outfile" \
              --actions-on-enter save-to-file --early-exit=save
          if [ -f "$outfile" ]; then
            notify-send "Screenshot" "Saved $(basename "$outfile")" || true
          else
            notify-send "Screenshot" "Discarded, nothing saved" || true
          fi
        '';
      };

      # Caps+4: pick a window with the mouse, capture exactly it, open the editor (the
      # CleanShot X click-a-window capture).
      #
      # The pick is a slurp overlay with one box per window on the focused lane:
      # the screen dims and the hovered window highlights, which is the shadow overlay a
      # bare `niri msg pick-window` (crosshair only, no pick UI) cannot offer. The boxes
      # come from tile_pos_in_workspace_view in niri's IPC, which stock niri fills for
      # floating windows only -- niri-ipc-geometry/ patches it in for tiled ones. Each
      # box is labelled with its window id and slurp -f '%l' hands the chosen id back,
      # so no geometry ever needs reverse-matching. If every window reads null (stock
      # niri: patch dropped on a bump, or standalone HM), the script FALLS BACK to
      # pick-window -- same capture, no highlight -- instead of breaking.
      #
      # Either picker FAILS GRACEFULLY on a 10s timeout synced to the notification's
      # countdown: `timeout` kills slurp or the IPC client (niri drops pick mode with
      # the dead connection), so the pick state never outlives the notification and
      # Escape is a choice rather than the only exit. Timeout, Escape, and click each
      # announce their outcome.
      #
      # `screenshot-window --id` then captures that window compositor-side -- any
      # window, not just the focused one. It cannot write to stdout; it writes the
      # CLIPBOARD (plus niri's screenshot-path), so the clipboard is the transport into
      # satty, and the raw shot staying on it afterwards is a side effect of that, not a
      # choice. The hash loop exists because the action's IPC reply does not guarantee
      # the clipboard offer is up yet, and a bare `wl-paste` could read a stale image
      # from an earlier copy: wait until the clipboard's content actually changes, give
      # up after ~2s. niri comes from the session PATH for the same socket-match reason
      # as shot-screen-edit above.
      shotWindowEdit = pkgs.writeShellApplication {
        name = "shot-window-edit";
        runtimeInputs = [
          pkgs.jq
          pkgs.slurp
          pkgs.satty
          pkgs.wl-clipboard
          pkgs.libnotify
          pkgs.coreutils
        ];
        text = ''
          mkdir -p "${shotDir}"

          # One box per window on the focused lane, in global logical coordinates
          # (slurp and grim share that space): output position + tile position in the
          # lane view. Windows with null geometry are skipped; if that empties the
          # list, the fallback below takes over.
          ws=$(niri msg --json workspaces | jq -c '[.[] | select(.is_focused)][0]')
          wsid=$(printf '%s' "$ws" | jq -r '.id')
          wsout=$(printf '%s' "$ws" | jq -r '.output')
          read -r ox oy < <(niri msg --json outputs \
            | jq -r --arg o "$wsout" 'to_entries[] | select(.value.name == $o or .key == $o)
                | .value.logical | "\(.x) \(.y)"' | head -n1)
          rects=$(niri msg --json windows | jq -r --argjson wsid "$wsid" \
            --argjson ox "''${ox:-0}" --argjson oy "''${oy:-0}" '
              .[] | select(.workspace_id == $wsid and .layout.tile_pos_in_workspace_view != null)
              | "\(($ox + .layout.tile_pos_in_workspace_view[0]) | round),\(($oy + .layout.tile_pos_in_workspace_view[1]) | round) \(.layout.tile_size[0] | round)x\(.layout.tile_size[1] | round) \(.id)"')

          notify-send -t 10000 "Screenshot" "Click a window to capture (10s), Esc cancels" || true
          rc=0
          if [ -n "$rects" ]; then
            id=$(printf '%s\n' "$rects" | timeout 10 slurp -r -f '%l') || rc=$?
          else
            out=$(timeout 10 niri msg --json pick-window 2>/dev/null) || rc=$?
            id=$(printf '%s' "$out" | jq -r '.id // empty' 2>/dev/null) || id=""
          fi
          if [ "$rc" -eq 124 ]; then
            notify-send -t 3000 "Screenshot" "Timed out, nothing captured" || true
            exit 0
          fi
          if [ "$rc" -ne 0 ] || [ -z "''${id:-}" ]; then
            notify-send -t 2000 "Screenshot" "Canceled, nothing captured" || true
            exit 0
          fi

          before=$( (wl-paste --type image/png 2>/dev/null || true) | sha256sum)
          niri msg action screenshot-window --id "$id"
          for _ in $(seq 1 20); do
            now=$( (wl-paste --type image/png 2>/dev/null || true) | sha256sum)
            if [ "$now" != "$before" ]; then
              notify-send -t 2000 "Screenshot" "Window captured, opening editor" || true
              outfile="${shotDir}/shot-$(date +%Y%m%d-%H%M%S).png"
              wl-paste --type image/png \
                | satty --filename - \
                    --output-filename "$outfile" \
                    --actions-on-enter save-to-file --early-exit=save
              if [ -f "$outfile" ]; then
                notify-send "Screenshot" "Saved $(basename "$outfile")" || true
              else
                notify-send "Screenshot" "Discarded, nothing saved" || true
              fi
              exit 0
            fi
            sleep 0.1
          done
          notify-send "Screenshot" "Window capture failed: clipboard never updated" || true
          exit 1
        '';
      };

      # Caps+6: screen-recording toggle. First press starts, second stops. gpu-screen-recorder uses
      # NVENC on the NVIDIA GPU and the xdg-desktop-portal screencast source (-w portal), the
      # universal Wayland path; -restore-portal-session yes reuses the picker choice so it only
      # prompts once. -a default_output records workspace audio. setsid -f fully detaches it so it
      # survives this script exiting; stopping with SIGINT flushes and finalizes the mp4.
      # pkill/pgrep match the full command line (-f) because the process name is truncated to 15
      # chars in /proc comm.
      screenrecToggle = pkgs.writeShellApplication {
        name = "screenrec-toggle";
        runtimeInputs = [
          pkgs.gpu-screen-recorder
          pkgs.util-linux
          pkgs.procps
          pkgs.libnotify
          pkgs.coreutils
        ];
        text = ''
          if pgrep -f gpu-screen-recorder >/dev/null; then
            pkill -INT -f gpu-screen-recorder
            notify-send "Screen recording" "Saved to ${recDir}" || true
          else
            mkdir -p "${recDir}"
            setsid -f gpu-screen-recorder -w portal -restore-portal-session yes -f 60 \
              -a default_output -o "${recDir}/rec-$(date +%Y%m%d-%H%M%S).mp4"
            notify-send "Screen recording" "Started (press again to stop)" || true
          fi
        '';
      };
    in
    {
      config = lib.mkIf onNiri {
        home.packages = [
          shotRegionCopy
          shotOcr
          shotRegionEdit
          shotScreenEdit
          shotWindowEdit
          screenrecToggle
          # Also on PATH for direct/manual use and the app launcher:
          pkgs.satty
          pkgs.grim
          pkgs.slurp
          pkgs.tesseract
          pkgs.gpu-screen-recorder
          pkgs.kooha # simple one-click GUI recorder (no keybind; launch from Mod+Space)
        ];

        # kooha is the one capture tool here with its own settings store, so pointing it at
        # ~/inbox is a dconf write rather than a string in a script. Declared, and therefore
        # REASSERTED AT EVERY ACTIVATION: picking another folder in kooha's own save dialog
        # holds until the next rebuild and then reverts. Same trade-off weather/mousam.nix
        # takes, and the reason is the same -- the value belongs to this file.
        dconf.settings."io/github/seadve/Kooha".saving-location = koohaSavingLocation;
      };
    };
}
