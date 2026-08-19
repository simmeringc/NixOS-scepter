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
# The six capture actions (script -> Caps binding -> behavior). Ladder order is by target
# then destination (2026-08-18): 1-3 pick what, 4-5 open the editor, 6 records.
#   shot-region-copy  Caps+1  region select -> PNG straight to the clipboard, no editor.
#   shot-ocr          Caps+2  region select -> OCR (tesseract) -> recognized text to clipboard.
#   shot-window-copy  Caps+3  click a window -> that window to clipboard + saved file (niri).
#   shot-region-edit  Caps+4  region select -> satty annotation editor; Enter saves to disk and
#                             exits, the clipboard is left untouched.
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
# Saved screenshots land in ~/Pictures/Screenshots, recordings in ~/Videos.
#
# Gated on the niri desktop (inert under gnome/plasma, which have their own tooling); the osConfig
# read uses an `or` default for the standalone Home Manager path (README.md §5.4, §6), matching the
# other niri session modules.
{
  flake.modules.homeManager.niri =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      # Save locations. The editor scripts mkdir these because neither grim nor satty creates
      # parents. Literal shell strings ($HOME expands at runtime), not Nix paths.
      shotDir = "$HOME/Pictures/Screenshots";
      recDir = "$HOME/Videos";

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

      # Caps+2: region -> OCR -> text to clipboard (CleanShot's text-recognition). tesseract reads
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

      # Caps+4: region -> satty editor -> save to disk, no clipboard. --actions-on-enter
      # save-to-file makes Enter write the file (never the clipboard) and --early-exit=save closes
      # satty once saved. No --copy-command is set, so nothing auto-copies; satty's manual copy
      # button still works (wl-clipboard is on PATH) if you ever want it.
      shotRegionEdit = pkgs.writeShellApplication {
        name = "shot-region-edit";
        runtimeInputs = [
          pkgs.grim
          pkgs.slurp
          pkgs.satty
          pkgs.wl-clipboard
          pkgs.coreutils
        ];
        text = ''
          mkdir -p "${shotDir}"
          region=$(slurp -d) || exit 0
          grim -g "$region" - \
            | satty --filename - \
                --output-filename "${shotDir}/shot-$(date +%Y%m%d-%H%M%S).png" \
                --actions-on-enter save-to-file --early-exit=save
        '';
      };

      # Caps+5: whole screen -> satty editor -> save to disk, no clipboard. Same
      # save-not-copy behavior as Caps+3.
      #
      # "Whole screen" is the FOCUSED OUTPUT, asked of niri, never bare `grim -`: with no
      # -g grim composites the entire layout, and this layout parks DP-1/DP-2 (desktops
      # parking, Sunshine) at 20000+. The resulting ~22000x22500 canvas made grim
      # segfault outright (exit 139, 2026-08-18), which presented as Caps+4 doing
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
          pkgs.coreutils
        ];
        text = ''
          mkdir -p "${shotDir}"
          out=$(niri msg --json focused-output | jq -r '.name')
          grim -o "$out" - \
            | satty --filename - \
                --output-filename "${shotDir}/shot-$(date +%Y%m%d-%H%M%S).png" \
                --actions-on-enter save-to-file --early-exit=save
        '';
      };

      # Caps+3: pick a window with the mouse, capture exactly it (the CleanShot X
      # click-a-window capture). Both halves are niri built-ins: `pick-window` runs the
      # compositor's interactive picker (hover highlights, click chooses, Escape
      # cancels), `screenshot-window --id` then captures that window compositor-side --
      # any window, not just the focused one, with none of the geometry math a
      # slurp-rectangles approach would need (window positions via IPC proved
      # unreliable: tile_pos_in_workspace_view reads null even for focused windows).
      # niri puts the shot on the clipboard and saves to its screenshot-path (the
      # default lands in ~/Pictures/Screenshots). niri comes from the session PATH for
      # the same socket-match reason as shot-screen-edit above.
      shotWindowCopy = pkgs.writeShellApplication {
        name = "shot-window-copy";
        runtimeInputs = [
          pkgs.jq
          pkgs.libnotify
          pkgs.coreutils
        ];
        text = ''
          id=$(niri msg --json pick-window | jq -r '.id // empty') || exit 0
          [ -n "$id" ] || exit 0
          niri msg action screenshot-window --id "$id"
          notify-send "Screenshot" "Window copied to clipboard and saved" || true
        '';
      };

      # Caps+6: screen-recording toggle. First press starts, second stops. gpu-screen-recorder uses
      # NVENC on the NVIDIA GPU and the xdg-desktop-portal screencast source (-w portal), the
      # universal Wayland path; -restore-portal-session yes reuses the picker choice so it only
      # prompts once. -a default_output records desktop audio. setsid -f fully detaches it so it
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
          shotWindowCopy
          screenrecToggle
          # Also on PATH for direct/manual use and the app launcher:
          pkgs.satty
          pkgs.grim
          pkgs.slurp
          pkgs.tesseract
          pkgs.gpu-screen-recorder
          pkgs.kooha # simple one-click GUI recorder (no keybind; launch from Mod+Space)
        ];
      };
    };
}
