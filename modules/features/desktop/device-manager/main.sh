# Device Manager usage + dispatch. Last file in the device-manager.nix composition, so
# every cmd_* is defined by the time the case below executes. New subcommands register
# here.

usage() {
  cat <<'EOF'
device-manager: what is going on with my devices?
  (subsystems/device-management/ - displays in 2026-08-18_display-manager-design.md,
   sound/mic/bluetooth in 2026-08-19_device-manager-expansion.md)

read (all user-level, all live):
  device-manager overview [--json] [--only a,b] [--ddc]
                                        everything cheap; --ddc joins brightness
  device-manager outputs [--json]      what the compositor believes
  device-manager drm [--json]          what the hardware believes
  device-manager color [--json]        srgb-clamp mode and revive state
  device-manager warmth [--json]       which gamma engine holds the ramps, at what values
  device-manager brightness [--json]   DDC read (slow; I2C)
                            --rescan   rediscover which i2c bus each connector is on
  device-manager streaming [--json]    sunshine service / conf / live session
  device-manager audio [--json]        every sink and source, via wpctl
  device-manager lanes [--json]        the output lanes: labels, sunshine capture pin,
                                        second-lane mirror (isolation watchdog)
  device-manager typography [--json]   what each font request resolves to, how FreeType
                                        is told to draw it, and whether this session
                                        still matches the configuration
  device-manager mic [--json]          who is listening + the voxtype units
  device-manager dictation [--json]    voxtype daemon detail (slow; ~45 execs)
  device-manager bluetooth [--json]    adapter and devices, via bluetoothctl
  device-manager barstate [--json]     one small object for the System Settings rollup

place (niri msg; session-temporary, never writes config.kdl):
  device-manager place <output> <x> <y>  put an output at exact coordinates
  device-manager snap <output>           put it against the primary's right edge
  device-manager park <output>           return it to its far-corner parking spot

displays (the only writers). Three layers stack on the glass and each has its own dial:

  panel, resident in the monitor over DDC:
  device-manager set-brightness <0-100> [--output NAME]   DDC VCP 0x10
  device-manager set-contrast <0-100> [--output NAME]     DDC VCP 0x12
  device-manager ddc-rescan            remap connectors to i2c buses (they renumber)

  warm layer, one gamma client at a time (~/.config/niri/warm-layer):
  device-manager warmth-engine <gamma-hold|night-light|off>   no arg = report
  device-manager warmth-set [--output NAME] <r> <g> <b>
                                         per-channel multipliers, each 0.05-1.0
  device-manager warmth-level [--output NAME] <0-125>
                                         one dial along the measured curve; 100 = lived white
  device-manager warmth-reset [--output NAME]
                                         back to the default (per-output: drop the override)
  device-manager warmth-temp <kelvin>    the night-light engine's one dial (input K)

  calibration, in the patched niri:
  device-manager color-mode [clamp|off] [--no-apply]      write the mode file and
                                        re-arm scanout (one blink); no arg = report
  device-manager stream-output <DP-2|DP-3> [--yes]        the plug-day switch:
                                        DP-3 = mirror, DP-2 = dedicated Mac desktop
                                        (DP-2 refuses while the connector sits at its
                                        no-EDID fallback, i.e. no dummy plug seated)
  device-manager stream-restart        restart sunshine
  device-manager stream-gate <output>  wait for the output's real mode (sunshine prep
                                        entry; non-zero refusal aborts the session)
  device-manager webui                 open sunshine's own configuration UI

sound (wpctl; volume capped at 100, louder is a mixer decision):
  device-manager set-volume <0-100> [--id N]       default sink unless --id
  device-manager set-mic-volume <0-100> [--id N]   default source unless --id
  device-manager mute [--id N]                     toggle sink mute
  device-manager mic-mute [--id N]                 toggle source mute
  device-manager default-sink <id>                 wpctl set-default
  device-manager default-source <id>               wpctl set-default
  device-manager duo [<id|node>|off]               mirror the default sink onto ONE more
                                                   lane (manual; transient unit; no arg
                                                   reports)
  device-manager stream-repin                      re-pin sunshine's capture to its own
                                                   stream sink after a stray mixer move
  device-manager mixer                             open pavucontrol

microphone stack:
  device-manager voxtype-restart       restart daemon + ptt watcher + ducking
  device-manager voxtype-config        the voxtype configuration TUI

bluetooth (bluetoothctl):
  device-manager bt-power <on|off>
  device-manager bt-connect <mac>
  device-manager bt-disconnect <mac>
  device-manager bt-gui                open blueman-manager

  device-manager gui                   open System Settings at the Devices section

There is deliberately no generic DDC passthrough: DDC color writes corrupt the LG's
state until a modeset (design doc D2). Brightness and contrast are the whole DDC
surface, and screen colour is moved on the two layers above it instead. Colorimetry
lives in subsystems/color-management/tools/, not here.
EOF
}

case "${1:-}" in
  overview) shift; cmd_overview "$@" ;;
  outputs) shift; cmd_outputs "$@" ;;
  drm) shift; cmd_drm "$@" ;;
  color) shift; cmd_color "$@" ;;
  warmth) shift; cmd_warmth "$@" ;;
  brightness) shift; cmd_brightness "$@" ;;
  streaming) shift; cmd_streaming "$@" ;;
  audio | sound) shift; cmd_audio "$@" ;;
  lanes) shift; cmd_lanes "$@" ;;
  mic) shift; cmd_mic "$@" ;;
  typography) shift; cmd_typography "$@" ;;
  dictation) shift; cmd_dictation "$@" ;;
  bluetooth | bt) shift; cmd_bluetooth "$@" ;;
  barstate) shift; cmd_barstate "$@" ;;
  place) shift; cmd_place "$@" ;;
  snap) shift; cmd_snap "$@" ;;
  park) shift; cmd_park "$@" ;;
  set-brightness) shift; cmd_set_brightness "$@" ;;
  set-contrast) shift; cmd_set_contrast "$@" ;;
  ddc-rescan) shift; cmd_ddc_rescan "$@" ;;
  warmth-engine) shift; cmd_warmth_engine "$@" ;;
  warmth-set) shift; cmd_warmth_set "$@" ;;
  warmth-level) shift; cmd_warmth_level "$@" ;;
  warmth-reset) shift; cmd_warmth_reset "$@" ;;
  warmth-temp) shift; cmd_warmth_temp "$@" ;;
  color-mode) shift; cmd_color_mode "$@" ;;
  stream-output) shift; cmd_stream_output "$@" ;;
  stream-restart) shift; cmd_stream_restart "$@" ;;
  stream-gate) shift; cmd_stream_gate "$@" ;;
  webui) shift; cmd_webui "$@" ;;
  set-volume) shift; cmd_set_volume "$@" ;;
  set-mic-volume) shift; cmd_set_mic_volume "$@" ;;
  mute) shift; cmd_mute "$@" ;;
  mic-mute) shift; cmd_mic_mute "$@" ;;
  default-sink) shift; cmd_default_sink "$@" ;;
  default-source) shift; cmd_default_source "$@" ;;
  duo) shift; cmd_duo "$@" ;;
  stream-repin) shift; cmd_stream_repin "$@" ;;
  mixer) shift; cmd_mixer "$@" ;;
  voxtype-restart) shift; cmd_voxtype_restart "$@" ;;
  voxtype-config) shift; cmd_voxtype_config "$@" ;;
  bt-power) shift; cmd_bt_power "$@" ;;
  bt-connect) shift; cmd_bt_connect "$@" ;;
  bt-disconnect) shift; cmd_bt_disconnect "$@" ;;
  bt-gui) shift; cmd_bt_gui "$@" ;;
  gui) shift; cmd_gui "$@" ;;
  -h | --help | help | "") usage ;;
  *) usage; die "unknown command: $1" ;;
esac
