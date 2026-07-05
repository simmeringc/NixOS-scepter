# CleanShot-X-style screenshot / screen-capture stack for the niri session.
#
# macOS ships one unified app (CleanShot X). Wayland deliberately forbids any single app from
# grabbing the whole screen (a privacy boundary), so the same capability is assembled from small
# single-purpose tools piped together. This module ships those tools and wraps each pipeline in a
# self-contained script, so config.kdl can call them by bare name with no nested-quote escaping in
# KDL. The keybinds live in config.kdl (the Print-key family); this file owns the tools + scripts.
#
# The pipeline:
#   grim                capture raw pixels from the compositor.
#   slurp               interactive drag-to-select region (grim -g "$(slurp)").
#   satty               annotation editor (arrows, boxes, blur, text): the CleanShot-like part.
#   tesseract           OCR (recognize text in a selected region), copied to the clipboard.
#   gpu-screen-recorder video via NVENC on the NVIDIA GPU (ShadowPlay-style), through the
#                       xdg-desktop-portal screencast source that programs.niri wires up. kooha is
#                       the simple one-click GUI recorder (no keybind; launch from Mod+Space).
#   wl-copy             (wl-clipboard, also provided by niri-clipboard.nix) puts results on the
#                       Wayland clipboard. Re-listed as a script runtimeInput so each script is
#                       self-contained and does not depend on module load order.
#
# Captures never touch disk unless you save from satty; satty copies the annotated result to the
# clipboard itself. Saved files land in ~/Pictures/Screenshots, recordings in ~/Videos.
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

      # Save locations. The scripts mkdir these because neither grim nor satty creates parents.
      # These are literal shell strings ($HOME expands at runtime), not Nix paths.
      shotDir = "$HOME/Pictures/Screenshots";
      recDir = "$HOME/Videos";

      # Region -> annotate: the everyday CleanShot capture. slurp -d shows pixel dimensions while
      # dragging; a cancelled selection (Escape) exits cleanly before anything is captured. grim
      # pipes the PNG into satty over stdin (--filename -); satty copies the annotated result via
      # wl-copy and closes after the first action (--early-exit).
      shotRegion = pkgs.writeShellApplication {
        name = "shot-region";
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
            | satty --filename - --copy-command wl-copy --early-exit \
                --output-filename "${shotDir}/shot-$(date +%Y%m%d-%H%M%S).png"
        '';
      };

      # Whole screen -> annotate. grim with no -g grabs the full layout (single monitor here).
      shotScreen = pkgs.writeShellApplication {
        name = "shot-screen";
        runtimeInputs = [
          pkgs.grim
          pkgs.satty
          pkgs.wl-clipboard
          pkgs.coreutils
        ];
        text = ''
          mkdir -p "${shotDir}"
          grim - \
            | satty --filename - --copy-command wl-copy --early-exit \
                --output-filename "${shotDir}/shot-$(date +%Y%m%d-%H%M%S).png"
        '';
      };

      # OCR: select a region, recognize its text, copy it to the clipboard (CleanShot's
      # text-recognition feature). tesseract reads the PNG on stdin and writes plain text on stdout.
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

      # Screen-recording toggle: first press starts, second stops. gpu-screen-recorder uses NVENC on
      # the NVIDIA GPU and the xdg-desktop-portal screencast source (-w portal), the universal
      # Wayland path; -restore-portal-session yes reuses the picker choice so it only prompts once.
      # -a default_output records desktop audio. setsid -f fully detaches it so it survives this
      # script exiting; stopping with SIGINT flushes and finalizes the mp4. pkill/pgrep match on the
      # full command line (-f) because the process name is truncated to 15 chars in /proc comm.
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
          shotRegion
          shotScreen
          shotOcr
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
