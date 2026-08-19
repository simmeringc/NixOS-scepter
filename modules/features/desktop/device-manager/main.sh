# Device Manager usage + dispatch. Last file in the device-manager.nix composition, so
# every cmd_* is defined by the time the case below executes. New subcommands register
# here.

usage() {
  cat <<'EOF'
device-manager: what is going on with my displays?
  (subsystems/device-management/2026-08-18_device-manager-design.md)

read (all user-level, all live):
  device-manager overview [--json] [--only a,b] [--ddc]
                                        everything cheap; --ddc joins brightness
  device-manager outputs [--json]      what the compositor believes
  device-manager drm [--json]          what the hardware believes
  device-manager color [--json]        srgb-clamp mode and revive state
  device-manager brightness [--json]   DDC read (slow; I2C)
  device-manager streaming [--json]    sunshine service / conf / live session
  device-manager barstate [--json]     one small object for the bar capsule

place (niri msg; session-temporary, never writes config.kdl):
  device-manager place <output> <x> <y>  put an output at exact coordinates
  device-manager snap <output>           put it against the primary's right edge
  device-manager park <output>           return it to its far-corner parking spot

set (the only writers):
  device-manager set-brightness <0-100> [--output NAME]   DDC VCP 0x10
  device-manager set-contrast <0-100> [--output NAME]     DDC VCP 0x12
  device-manager color-mode [clamp|off] [--no-apply]      write the mode file and
                                        re-arm scanout (one blink); no arg = report
  device-manager stream-output <DP-2|DP-3> [--yes]        the plug-day switch:
                                        DP-3 = mirror, DP-2 = dedicated Mac desktop
                                        (DP-2 refuses while the connector sits at its
                                        no-EDID fallback, i.e. no dummy plug seated)
  device-manager stream-restart        restart sunshine
  device-manager webui                 open sunshine's own configuration UI

  device-manager gui                   open the Device Manager window

There is deliberately no generic DDC passthrough: DDC color writes corrupt the LG's
state until a modeset (design doc D2). Brightness and contrast are the whole DDC
surface. Colorimetry lives in subsystems/color-management/tools/, not here.
EOF
}

case "${1:-}" in
  overview) shift; cmd_overview "$@" ;;
  outputs) shift; cmd_outputs "$@" ;;
  drm) shift; cmd_drm "$@" ;;
  color) shift; cmd_color "$@" ;;
  brightness) shift; cmd_brightness "$@" ;;
  streaming) shift; cmd_streaming "$@" ;;
  barstate) shift; cmd_barstate "$@" ;;
  place) shift; cmd_place "$@" ;;
  snap) shift; cmd_snap "$@" ;;
  park) shift; cmd_park "$@" ;;
  set-brightness) shift; cmd_set_brightness "$@" ;;
  set-contrast) shift; cmd_set_contrast "$@" ;;
  color-mode) shift; cmd_color_mode "$@" ;;
  stream-output) shift; cmd_stream_output "$@" ;;
  stream-restart) shift; cmd_stream_restart "$@" ;;
  webui) shift; cmd_webui "$@" ;;
  gui) shift; cmd_gui "$@" ;;
  -h | --help | help | "") usage ;;
  *) usage; die "unknown command: $1" ;;
esac
