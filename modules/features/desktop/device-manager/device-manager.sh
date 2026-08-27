# Device Manager: collectors and actions. The brain behind the app
# (subsystems/app-design/quickshell/2026-08-17_style-guide.md: the CLI owns everything, the GUI is
# a face). Composed by device-manager.nix with main.sh (usage + dispatch) appended last,
# so every cmd_* below is defined by the time its case runs.
#
# The question this tool answers is "what is going on with my devices" - the session's
# peripherals: displays (2026-08-18_display-manager-design.md, which opens by observing
# the display half took four different shells to answer the night the TV became a
# fourth output), and since 2026-08-19 sound, microphone and Bluetooth
# (2026-08-19_device-manager-expansion.md), both under subsystems/device-management/.
# The inputs: niri's IPC for what the compositor believes, /sys/class/drm for what the
# hardware believes (the two disagree exactly when something is wrong), the srgb-clamp
# runtime mode file, the warm-layer state file plus its two engines, DDC for panel
# brightness, Sunshine's service/conf/log triple for who else is watching, wpctl for
# every sink and source, privacy-status plus the voxtype units for who is listening, and
# bluetoothctl for what connects wirelessly.
#
# THREE LAYERS TOUCH THE GLASS AND THIS TOOL KEEPS THEM APART, because they fail
# differently and only one of them is a preference:
#
#   panel        DDC VCP 0x10/0x12, resident in the monitor, survives everything
#   warm layer   wlr gamma ramps, one client at a time, held by gamma-hold or wlsunset
#   calibration  DEGAMMA -> CTM -> GAMMA inside the patched niri; correctness, not taste
#
# The warm layer's model, its state file and both engines are warm-layer.nix's; this tool
# reads and writes them and owns no policy of its own.
#
# NO ROOT ANYWHERE. Unlike Disk Manager, every collector here is user-level: the niri
# socket is the user's, /sys/class/drm is world-readable, ddcutil reaches i2c via the
# i2c group, and Sunshine is a user service with user-owned files. So there is no root
# collector timer and no /run handoff: every read is live.
#
# COST (the LAUREL execve budget, 2026-08-17_style-guide.md). `overview` without --ddc measures 19
# execve (strace -f -c, 2026-08-18): one niri call, one wc across every EDID, two
# systemctl shows, tail+awk over the log plus its jq validation, and one jq per
# section plus the single merge jq. DDC is the expensive outlier - an I2C transaction measured in hundreds of
# milliseconds - so brightness is NOT in the default overview; the app reads it on page
# open and after a set, never on a timer.
#
# `warmth` joined the default set on 2026-08-21, taking the default overview from 43 to
# 49 execve (measured, same method): a systemctl show and its jq, the Noctalia settings
# read, one pgrep covering both engines, the config read, and the assembly jq. It earns
# the six because it is state a person changes by hand and expects the window to already
# know about. The state file is read with a bash builtin and both engines share one
# pgrep for the same reason - the naive shape of this collector measured 9.
#
# `lanes` joined the default set on 2026-08-22, +3 execve measured (one pw-dump, its
# jq, the lane-map read; 52 to 55 on the day - the old set had drifted from the 49
# above, bluetooth's per-device walk moves with the paired list). It is the isolation
# watchdog: whether Sunshine's capture is still
# pinned to its own stream sink or has been dragged onto the default by a stray
# metadata move - the failure that had every lane playing to the Mac - and that state
# must be on the poll path or the Sound page reads green while the leak is live.
#
# `ddcutil detect` is worse than DDC itself - ~9 seconds, because it probes buses that
# will never answer - so connector-to-bus discovery runs once per session and caches
# (see _ddc_scan).
#
# DDC IS BRIGHTNESS AND CONTRAST ONLY, BY CONSTRUCTION (design doc D2). DDC *color*
# writes on the LG do not commit and corrupt the panel state until a modeset (found
# during calibration). There is deliberately no generic setvcp passthrough
# in this file; the two cmd_set_* below name their VCP codes and nothing else can.
# Screen colour moves on the warm layer and the calibration instead, which is why those
# two exist as separate surfaces rather than as more VCP codes.

DM_CONFIG=/etc/device-manager/config.json
CLAMP_MODE_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/niri/srgb-clamp-mode"
# Read on every clamp apply when the mode is "warm". Nine floats, row-major, comments after
# '#'. Absent means the patch's built-in matrix.
CLAMP_MATRIX_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/niri/srgb-clamp-matrix"
# The warm layer's seam, owned by warm-layer.nix: one line reading `off`, `night-light
# [kelvin]`, or three gamma multipliers. Missing means the measured default. The login
# units read it, so anything written here survives a relogin.
WARM_STATE_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/niri/warm-layer"
NOCTALIA_SETTINGS="${XDG_CONFIG_HOME:-$HOME/.config}/noctalia/settings.json"
# Connector -> i2c bus, discovered once per session. In XDG_RUNTIME_DIR because the
# mapping is only true for as long as the current driver state is (see _ddc_scan).
DDC_CACHE="${XDG_RUNTIME_DIR:-/tmp}/device-manager/ddc-buses.json"
SUNSHINE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/sunshine"
SUNSHINE_CONF="$SUNSHINE_DIR/sunshine.conf"
SUNSHINE_LOG="$SUNSHINE_DIR/sunshine.log"
SUNSHINE_STATE="$SUNSHINE_DIR/sunshine_state.json"

die() {
  echo "device-manager: $*" >&2
  exit 1
}

have() { command -v "$1" >/dev/null 2>&1; }

# Declared config, rendered from the nix options by device-manager.nix so the tool and
# the configuration cannot disagree (same shape as /etc/security-manager/config.json). Absent
# config degrades to defaults that are correct for this machine today.
cfg_raw() {
  local key="$1" fallback="$2" v=""
  if [ -r "$DM_CONFIG" ]; then
    v="$(jq -c --arg k "$key" '.[$k] // empty' "$DM_CONFIG" 2>/dev/null || true)"
  fi
  [ -n "$v" ] && printf '%s' "$v" || printf '%s' "$fallback"
}

# ----------------------------------------------------------------- collectors ---------
#
# Each collector is INDEPENDENTLY FAILSAFE (2026-08-17_style-guide.md): it can never emit invalid JSON,
# and it degrades into a field naming what is missing, never into a plausible default.
# "niri did not answer" must never render as "this machine has no displays".

# What the compositor believes: every output with identity, mode, logical geometry, and
# the role the declared config assigns it. An output the config does not know is
# role "unknown" - the TV case, and the reason the bar dot exists (design doc D6).
# `fallback` marks a forced connector sitting at its no-EDID 1024x768 default, which is
# what a missing dummy plug looks like from software.
collect_outputs() {
  local raw roles expected
  raw="$(niri msg -j outputs 2>/dev/null || true)"
  if [ -z "$raw" ]; then
    printf '{"available":false,"reason":"niri IPC did not answer","list":[]}'
    return 0
  fi
  roles="$(cfg_raw roles '{"DP-3":"primary","DP-1":"parking","DP-2":"stream","HDMI-A-2":"tv"}')"
  expected="$(cfg_raw expectedModes '{"DP-2":[3456,2234]}')"
  jq -c --argjson roles "$roles" --argjson exp "$expected" '
    {available: true, reason: null,
     list: [ to_entries[] | .value | {
       name, make, model, serial,
       mode: (if .current_mode != null and .modes[.current_mode] != null
              then (.modes[.current_mode]
                    | {width, height, refresh: ((.refresh_rate // 0) / 1000)})
              else null end),
       logical, vrr: .vrr_enabled,
       # Millimetres, or null for a sink that declares none (a dummy plug, a forced
       # connector). Carried for the Typography page, which needs it with the mode to
       # get a pixel density; nothing else reads it.
       physical: .physical_size,
       role: ($roles[.name] // "unknown"),
       fallback: (($exp[.name] // null) as $e
                  | if $e == null or .current_mode == null then false
                    else (.modes[.current_mode]
                          | (.width != $e[0] or .height != $e[1]))
                    end)
     }]
     # Deterministic order: niri serializes its outputs from a map with no stable key
     # order, and unsorted cards reshuffle on every poll. Primary first, parking last.
     | sort_by([({"primary": 0, "stream": 1, "unknown": 2, "parking": 3}[.role] // 2), .name])}' <<<"$raw" 2>/dev/null ||
    printf '{"available":false,"reason":"unexpected niri JSON shape","list":[]}'
}

# What the hardware believes: connector status and EDID presence straight from
# /sys/class/drm. This is the layer that told the TV story - a connector can be
# "connected" with zero EDID bytes (a forced connector with no sink) or carry 256 bytes
# the compositor is not showing yet. Pure file reads plus one jq.
collect_drm() {
  local c rows="" edids=() sizes
  for c in /sys/class/drm/card*-*; do
    [ -e "$c/status" ] || continue
    case "$c" in *-Writeback-*) continue ;; esac # not a display, never will be
    edids+=("$c/edid")
  done
  if [ ${#edids[@]} -eq 0 ]; then
    printf '{"available":false,"reason":"no drm connectors under /sys/class/drm","list":[]}'
    return 0
  fi
  # One wc for every EDID rather than one per connector (stat lies on sysfs binary
  # attributes - it reports the allocated size, not the readable bytes, so it has to be
  # an actual read).
  sizes="$(command wc -c "${edids[@]}" 2>/dev/null || true)"
  declare -A esz
  local n f s e
  while read -r n f; do [ -n "$f" ] && esz["$f"]="$n"; done <<<"$sizes"
  for c in "${edids[@]%/edid}"; do
    # `|| fallback` on each read: a connector hot-unplugged mid-walk yanks its sysfs
    # files, and under set -e a bare failed read would kill the whole collector.
    s="$(<"$c/status")" || s="unknown"
    e="$(<"$c/enabled")" || e="unknown"
    rows="$rows${c##*/}\t$s\t$e\t${esz["$c/edid"]:-0}\n"
  done
  printf '%b' "$rows" | jq -cR '
    [inputs, .] | map(select(length > 0) | split("\t")
      | {connector: .[0], status: .[1], enabled: .[2], edidBytes: (.[3] | tonumber)})
    | {available: true, reason: null, list: sort_by(.connector)}' 2>/dev/null ||
    printf '{"available":false,"reason":"drm parse failed","list":[]}'
}

# The srgb-clamp posture: the runtime mode file (missing = full clamp, by the patch's
# own rule), whether the module is even in the running system (declared config), and the
# revive oneshot that re-arms scanout on born-dead boots. The mode file silently reading
# "off" is the exact state behind the "zero change" scare (subsystems/color-management);
# it grades warn in
# the app and must never render green.
collect_color() {
  local mode="absent" enabled unit matrix="none"
  if [ -r "$CLAMP_MODE_FILE" ]; then
    mode="$(<"$CLAMP_MODE_FILE")"
    mode="${mode//[$' \t\r\n']/}"
  fi
  enabled="$(cfg_raw clampEnabled 'false')"
  unit="$(systemctl --user show niri-srgb-scanout-revive \
    --property=ActiveState,SubState,Result,ExecMainExitTimestamp 2>/dev/null |
    jq -cRn '[inputs | split("=") | {(.[0]): (.[1:] | join("="))}] | add' || echo 'null')"
  # In "warm" the CTM carries the white point, so report where that matrix came from.
  # Without this the warmth section reads 1.0/1.0/1.0 -- correct for the gamma ramp, and a
  # lie about the screen, which is warm.
  if [ "$mode" = "warm" ]; then
    if [ -r "$CLAMP_MATRIX_FILE" ]; then matrix="override"; else matrix="built-in"; fi
  fi
  jq -cn --arg mode "$mode" --argjson enabled "$enabled" --argjson unit "$unit" \
     --arg matrix "$matrix" '
    {available: true, reason: null,
     moduleEnabled: $enabled,
     modeFile: $mode,
     effective: (if $enabled == false then "module-off"
                 elif $mode == "absent" then "clamp" else $mode end),
     warmthSource: (if $mode == "warm" then "ctm" else "gamma-ramp" end),
     ctmMatrix: $matrix,
     revive: $unit}'
}

# ---- DDC bus resolution --------------------------------------------------------------
#
# A CONNECTOR NAME IS STABLE; ITS I2C BUS NUMBER IS NOT. The NVIDIA driver hands out
# /dev/i2c-N in whatever order it enumerates, and that order moves - the LG sat on bus 8
# when this tool was written and answers on bus 9 today, which silently pointed the
# Brightness page at the VIZIO's mute bus and rendered the panel as "does not answer DDC".
# A wrong-but-plausible number is the worst failure shape there is, so the configuration
# now names CONNECTORS and the bus is discovered.
#
# `ddcutil detect` is the only thing that can answer this and it costs ~9 seconds, because
# it probes every bus including the ones that will never reply. So it runs once per
# session, is cached in XDG_RUNTIME_DIR (which dies with the login, exactly the lifetime
# of a driver's bus numbering), and is re-run on demand: on a miss, on a read failure, and
# whenever `ddc-rescan` asks.

_ddc_scan() {
  local raw
  raw="$(ddcutil detect --brief 2>/dev/null || true)"
  if [ -z "$raw" ]; then
    printf '{}'
    return 0
  fi
  # Blocks are separated by their unindented header. "Invalid display" blocks carry a bus
  # and a connector too - that is the VIZIO, which enumerates but never answers - so only
  # a real "Display N" block contributes a mapping.
  awk '
    function flush() {
      if (valid && conn != "" && bus != "")
        out = out (out == "" ? "" : ",") "\"" conn "\":" bus
      valid = 0; conn = ""; bus = ""
    }
    /^Display [0-9]+/  { flush(); valid = 1; next }
    /^[^[:space:]]/    { flush(); next }
    /I2C bus:/         { bus = $NF; sub(/.*i2c-/, "", bus) }
    /DRM connector:/   { conn = $NF; sub(/^card[0-9]+-/, "", conn) }
    END { flush(); printf "{%s}", out }
  ' <<<"$raw" 2>/dev/null || printf '{}'
}

_ddc_refresh_cache() {
  local scanned dir tmp
  scanned="$(_ddc_scan)"
  jq -e . >/dev/null 2>&1 <<<"$scanned" || return 1
  dir="${DDC_CACHE%/*}"
  mkdir -p "$dir" 2>/dev/null || return 1
  tmp="$(mktemp "$DDC_CACHE.XXXXXX")" || return 1
  if printf '%s\n' "$scanned" >"$tmp"; then
    mv "$tmp" "$DDC_CACHE"
  else
    rm -f "$tmp"
    return 1
  fi
}

# The bus for one connector, scanning first if the cache cannot answer. Empty means no
# display on that connector answers DDC at all, which is a fact, not a failure.
_ddc_bus() {
  local name="$1" bus=""
  if [ -r "$DDC_CACHE" ]; then
    bus="$(jq -r --arg n "$name" '.[$n] // empty' "$DDC_CACHE" 2>/dev/null || true)"
  fi
  if [ -z "$bus" ]; then
    _ddc_refresh_cache || true
    [ -r "$DDC_CACHE" ] &&
      bus="$(jq -r --arg n "$name" '.[$n] // empty' "$DDC_CACHE" 2>/dev/null || true)"
  fi
  printf '%s' "$bus"
}

cmd_ddc_rescan() {
  have ddcutil || die "ddcutil not installed"
  _ddc_refresh_cache || die "ddcutil detect did not answer"
  echo "device-manager: i2c buses rescanned -> $(jq -c . "$DDC_CACHE")"
}

# DDC brightness and contrast for the connectors declared to answer it (the LG; the VIZIO
# and the TV do not answer DDC and are excluded by the configuration, not probed - probing
# a mute display costs seconds of I2C retries).
# THE EXPENSIVE COLLECTOR: not part of the default overview, see the cost note up top.
collect_brightness() {
  local ddc entry name bus out b c presets
  ddc="$(cfg_raw ddcDisplays '["DP-3"]')"
  presets="$(cfg_raw brightnessPresets '[]')"
  if ! have ddcutil; then
    printf '{"available":false,"reason":"ddcutil not installed","list":[],"presets":[]}'
    return 0
  fi
  [ "${1:-}" = "--rescan" ] && _ddc_refresh_cache
  local list='[]'
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    bus="$(_ddc_bus "$name")"
    if [ -z "$bus" ]; then
      entry="$(jq -cn --arg n "$name" \
        '{name: $n, bus: null, supported: false,
          reason: "no i2c bus answers on this connector"}')"
      list="$(jq -c --argjson e "$entry" '. + [$e]' <<<"$list")"
      continue
    fi
    out="$(ddcutil getvcp 10 12 --bus "$bus" --brief 2>/dev/null || true)"
    b="$(awk '$2 == "10" {print $4"\t"$5}' <<<"$out")"
    if [ -z "$b" ]; then
      # A cached bus that stops answering is what a renumbering looks like from here.
      # Rescan once and retry before calling the panel dead: reporting a live monitor as
      # DDC-less is the exact wrong answer this collector used to give.
      _ddc_refresh_cache || true
      local rebus
      rebus="$(_ddc_bus "$name")"
      if [ -n "$rebus" ] && [ "$rebus" != "$bus" ]; then
        bus="$rebus"
        out="$(ddcutil getvcp 10 12 --bus "$bus" --brief 2>/dev/null || true)"
        b="$(awk '$2 == "10" {print $4"\t"$5}' <<<"$out")"
      fi
    fi
    c="$(awk '$2 == "12" {print $4"\t"$5}' <<<"$out")"
    if [ -z "$b" ]; then
      entry="$(jq -cn --arg n "$name" --argjson bus "$bus" \
        '{name: $n, bus: $bus, supported: false, reason: "no DDC response"}')"
    else
      local bv="${b%%$'\t'*}" bm="${b##*$'\t'}" cv=0 cm=100
      if [ -n "$c" ]; then
        cv="${c%%$'\t'*}"
        cm="${c##*$'\t'}"
      fi
      entry="$(jq -cn --arg n "$name" --argjson bus "$bus" \
        --argjson bv "$bv" --argjson bm "$bm" --argjson cv "$cv" --argjson cm "$cm" \
        '{name: $n, bus: $bus, supported: true,
          brightness: {value: $bv, max: $bm}, contrast: {value: $cv, max: $cm}}')"
    fi
    list="$(jq -c --argjson e "$entry" '. + [$e]' <<<"$list")"
  done < <(jq -r '.[]' <<<"$ddc")
  jq -cn --argjson l "$list" --argjson p "$presets" \
    '{available: true, reason: null, list: $l, presets: $p}'
}

# The warm layer: which of the two gamma engines owns the output ramps, at what values,
# and whether that matches what was asked for (warm-layer.nix owns the model). REQUESTED
# comes from the state file, EFFECTIVE from the machine - the unit that is actually up and
# Noctalia's actually-written setting. They disagree exactly when something went wrong,
# which on this layer means the other engine got to the ramps first, and that disagreement
# is the whole reason this collector reports both.
#
# Cheap enough for the poll path: one systemctl show, one pgrep, two file reads.
collect_warmth() {
  local state="absent" ref unit night running=false holding=false procs=""
  if [ -r "$WARM_STATE_FILE" ]; then
    # Builtin read, not head|tr: this collector is on the poll path and two forks to
    # look at one short line is two forks in the flight recorder every ten seconds.
    read -r state <"$WARM_STATE_FILE" || true
    state="${state//$'\r'/}"
    [ -n "$state" ] || state="absent"
  fi
  ref="$(cfg_raw warmLayer \
    '{"enabled":false,"red":"1.0000","green":"0.7013","blue":"0.4337","nightTemp":"3144","outputDefaults":{}}')"

  # No `jq -e .` validation on either of these, unlike the hand-built JSON elsewhere in
  # this file: both are jq's own output, so they are valid by construction, and the `||`
  # fallback covers the only other outcome. Two saved forks on the poll path.
  unit="$(systemctl --user show gamma-hold \
    --property=LoadState,ActiveState,SubState,Result 2>/dev/null |
    jq -cRn '[inputs | split("=") | {(.[0]): (.[1:] | join("="))}] | add' || echo 'null')"
  [ -n "$unit" ] || unit='null'

  night="$(jq -c '.nightLight // null' "$NOCTALIA_SETTINGS" 2>/dev/null || echo 'null')"
  [ -n "$night" ] || night='null'

  # Both engines are checked as PROCESSES, not only as units. A gamma-hold started by
  # hand - a systemd-run one-off while A/B testing a white, which is how this layer was
  # tuned in the first place - holds the ramps just as hard as the service does, and a
  # collector that only knew about the unit would report "off" at a screen that is
  # visibly warm.
  # One pgrep for both engines rather than one each, same reason as the read above.
  procs="$(pgrep -xl 'wlsunset|gamma-hold' 2>/dev/null || true)"
  case "$procs" in *wlsunset*) running=true ;; esac
  case "$procs" in *gamma-hold*) holding=true ;; esac

  # Per-output override lines (2+ of the state file). Shape mirrors what the hold
  # script accepts; a malformed line simply does not appear here, same as it does not
  # reach the ramps.
  local ov='[]'
  if [ -r "$WARM_STATE_FILE" ]; then
    ov="$(tail -n +2 "$WARM_STATE_FILE" 2>/dev/null | tr -d '\r' |
      jq -cRn '[inputs | select(length > 0) | split(" ") | map(select(length > 0))
                | select(length == 4)
                | {name: .[0], red: .[1], green: .[2], blue: .[3]}]' || echo '[]')"
    [ -n "$ov" ] || ov='[]'
  fi

  jq -cn --arg state "$state" --argjson ref "$ref" --argjson unit "$unit" \
    --argjson night "$night" --argjson wlsunset "$running" --argjson holding "$holding" \
    --argjson ov "$ov" '
    ($state | split(" ") | map(select(length > 0))) as $tok
    | ($ref.red + " " + $ref.green + " " + $ref.blue) as $refmult
    | (if $state == "absent" then $refmult
       elif $tok[0] == "off" or $tok[0] == "night-light" then $refmult
       else $state end) as $multstr
    | ($multstr | split(" ")) as $m
    | {available: true, reason: null,
       moduleEnabled: ($ref.enabled // false),
       stateFile: $state,
       # What the state file asks for. Missing file means the measured default, the same
       # "absent is the good state" rule the clamp mode file uses.
       requested: (if $state == "absent" then "gamma-hold"
                   elif $tok[0] == "off" then "off"
                   elif $tok[0] == "night-light" then "night-light"
                   else "gamma-hold" end),
       # What is actually holding the ramps right now.
       engine: (if ($unit.ActiveState // "") == "active" or $holding then "gamma-hold"
                elif ($night.enabled // false) or $wlsunset then "night-light"
                else "off" end),
       # Set when a gamma-hold is up but not the one this module manages: a hand-started
       # one-off, which will not survive a logout the way the unit does.
       unmanaged: ($holding and ($unit.ActiveState // "") != "active"),
       multipliers: {red: ($m[0] // null), green: ($m[1] // null), blue: ($m[2] // null)},
       overrides: $ov,
       # Declared resting states (module outputDefaults), same shape as overrides.
       # The hold script applies these only where no override line names the
       # connector, and the app labels them as declared rather than dialed.
       defaults: (($ref.outputDefaults // {}) | to_entries
                  | map((.value | split(" ")) as $p
                        | {name: .key, red: $p[0], green: $p[1], blue: $p[2]})),
       atReference: ($multstr == $refmult),
       reference: {red: $ref.red, green: $ref.green, blue: $ref.blue,
                   nightTemp: $ref.nightTemp},
       temp: (if $tok[0] == "night-light" and ($tok[1] // "") != "" then $tok[1]
              else ($night.nightTemp // $ref.nightTemp) end),
       unit: $unit,
       nightLight: $night,
       wlsunsetRunning: $wlsunset}'
}

# The Sunshine triple: the unit (is it running), the conf (what it WOULD stream), and
# the log tail (what it IS streaming). The conf's output_name maps to the two modes the
# pairing runbook defines: DP-3 = mirror interim, DP-2 = dedicated (needs the plug).
# Session liveness comes from the last start/disconnect marker pair in the log, encoder
# and bitrate from the lines inside the last session's segment. Capture errors are the
# black-screen family the runbook's failure-mode table names.
collect_streaming() {
  local svc conf_output="" conf_adapter="" conf_encoder="" conf_prep="" line k v
  svc="$(systemctl --user show sunshine \
    --property=ActiveState,SubState,ActiveEnterTimestamp,Result,NRestarts 2>/dev/null |
    jq -cRn '[inputs | split("=") | {(.[0]): (.[1:] | join("="))}] | add' || echo 'null')"

  if [ -r "$SUNSHINE_CONF" ]; then
    while IFS= read -r line; do
      k="${line%% =*}"
      v="${line#* = }"
      case "$k" in
        output_name) conf_output="$v" ;;
        adapter_name) conf_adapter="$v" ;;
        encoder) conf_encoder="$v" ;;
        global_prep_cmd) conf_prep="$v" ;;
      esac
    done <"$SUNSHINE_CONF"
  fi

  local paired='[]'
  [ -r "$SUNSHINE_STATE" ] &&
    paired="$(jq -c '[.root.named_devices[]?.name] // []' "$SUNSHINE_STATE" 2>/dev/null || echo '[]')"

  # One awk pass over the log tail: the newest session-start and disconnect markers
  # decide liveness; encoder/bitrate/monitor are the last seen values (probe lines at
  # service start also say "Streaming bitrate is 1000000", but any real session line
  # comes later in the tail and overwrites them). 1200 lines because one reconnect
  # logs ~100: the start marker must survive a fiddling burst or a live session reads
  # as ended. Error counters reset at each session start, so a recovered stream stops
  # wearing the previous session's failures.
  #
  # Every free-text field is escaped before it lands in the JSON (a log line owns its
  # content, including quotes and backslashes), and the result is still validated
  # below: this JSON is hand-built, and an invalid session object must degrade to
  # null rather than take the whole snapshot down with it (2026-08-17_style-guide.md).
  local sess='null'
  if [ -r "$SUNSHINE_LOG" ]; then
    sess="$(tail -n 1200 "$SUNSHINE_LOG" | awk '
      function esc(s) { gsub(/\\/, "\\\\", s); gsub(/"/, "\\\"", s); return s }
      /New streaming session started/ {
        started = NR; ts = substr($0, 2, 19); errs = 0; lasterr = "" }
      /CLIENT DISCONNECTED/           { ended = NR }
      match($0, /Creating encoder \[[a-z0-9_]+\]/) {
        enc = substr($0, RSTART + 18, RLENGTH - 19) }
      match($0, /Streaming bitrate is [0-9]+/) {
        bitrate = substr($0, RSTART + 21, RLENGTH - 21) }
      match($0, /Selected monitor \[[^]]+\]/) {
        mon = substr($0, RSTART + 18, RLENGTH - 19) }
      /Frame capture failed|Failed to create GBM|error rendering/ {
        errs++; lasterr = $0 }
      END {
        printf "{\"active\":%s,\"since\":\"%s\",\"encoder\":\"%s\",\"bitrate\":%s,", \
          (started > ended ? "true" : "false"), (started > ended ? ts : ""), esc(enc), \
          (bitrate == "" ? "null" : bitrate)
        printf "\"monitor\":\"%s\",\"captureErrors\":%d,\"lastError\":\"%s\"}", \
          esc(mon), errs, esc(lasterr)
      }' 2>/dev/null || echo 'null')"
    jq -e . >/dev/null 2>&1 <<<"$sess" || sess='null'
  fi

  jq -cn --argjson svc "$svc" --argjson sess "$sess" --argjson paired "$paired" \
    --arg output "$conf_output" --arg adapter "$conf_adapter" \
    --arg encoder "$conf_encoder" --arg prep "$conf_prep" '
    {available: true, reason: null,
     service: $svc,
     conf: {output: $output, adapter: $adapter, encoder: $encoder,
            prep: (if $prep == "" or $prep == "[]" then "empty" else "set" end)},
     mode: (if $output == "DP-3" then "mirror"
            elif $output == "DP-2" then "dedicated"
            elif $output == "" then "unset" else "other" end),
     paired: $paired,
     session: $sess}'
}

# What the session sounds like: every PipeWire sink and source through WirePlumber's
# wpctl, the canonical control plane (2026-08-19_device-manager-expansion.md: canonical
# tools, never reimplementations). One `wpctl status` carries
# id, default marker, volume and mute for everything; the awk below parses the Audio
# block and stops at the Video block, which repeats the same headers. Names are
# free text and get escaped; the result is validated like the session JSON, because
# hand-built JSON that cannot degrade is a snapshot-killer (guide's failsafe rule).
collect_audio() {
  local raw parsed
  raw="$(wpctl status 2>/dev/null || true)"
  if [ -z "$raw" ]; then
    printf '{"available":false,"reason":"wpctl did not answer (is PipeWire up?)","sinks":[],"sources":[]}'
    return 0
  fi
  parsed="$(awk '
    function esc(s) { gsub(/\\/, "\\\\", s); gsub(/"/, "\\\"", s); return s }
    /^Audio$/ { inaudio = 1 }
    /^Video$/ { inaudio = 0; sec = "" }
    inaudio && / Sinks:/   { sec = "sinks"; next }
    inaudio && / Sources:/ { sec = "sources"; next }
    inaudio && / (Filters:|Streams:|Devices:|Clients:)/ { sec = ""; next }
    sec != "" && match($0, /[0-9]+\. /) {
      line = $0
      # The default marker is the asterisk BEFORE the id; a name containing one
      # must not read as default.
      def = (substr(line, 1, RSTART - 1) ~ /\*/) ? "true" : "false"
      id = substr(line, RSTART, RLENGTH - 2)
      rest = substr(line, RSTART + RLENGTH)
      muted = (rest ~ /MUTED/) ? "true" : "false"
      vol = "null"
      if (match(rest, /\[vol: [0-9.]+/)) {
        vol = substr(rest, RSTART + 6, RLENGTH - 6)
        name = substr(rest, 1, RSTART - 2)
      } else {
        name = rest
      }
      sub(/[ \t]+$/, "", name)
      arr[sec] = arr[sec] (arr[sec] == "" ? "" : ",") \
        "{\"id\":" id ",\"name\":\"" esc(name) "\",\"default\":" def \
        ",\"volume\":" vol ",\"muted\":" muted "}"
    }
    END {
      printf "{\"available\":true,\"reason\":null,\"sinks\":[%s],\"sources\":[%s]}", \
        arr["sinks"], arr["sources"]
    }' <<<"$raw" 2>/dev/null || true)"
  jq -e . >/dev/null 2>&1 <<<"$parsed" && printf '%s' "$parsed" ||
    printf '{"available":false,"reason":"unexpected wpctl output shape","sinks":[],"sources":[]}'
}

# The output lanes: which sink is which, and whether selecting one actually isolates
# the sound. wpctl (collect_audio above) knows volumes; this reads the GRAPH (pw-dump):
# node names (wpctl prints only descriptions, and the declared lane labels key on the
# stable node name), Sunshine's capture stream, and the audio-duo mirror.
#
# The isolation model this watches (subsystems/remote-desktop/2026-08-17_sunshine-design.md):
# Sunshine creates per-layout virtual sinks each session (sink-sunshine-stereo/-surround51/
# -surround71), flips the default sink to the negotiated one at session start, captures THAT
# sink by name, and restores the old default when the last session ends. So the stream is
# just another lane: select a hardware sink and the Mac goes silent, select the stream sink
# and the room does. That holds only while the capture stays pinned - one metadata move
# (a mixer drag, `target.node -1`) re-targets it onto whatever is default, and then every
# lane plays to the Mac. Seen live 2026-08-22; `stream-repin` is the undo, and `isolated`
# false is what the Sound page grades warn on.
#
# The two surround sinks are dead weight for a stereo client, but they must NOT be
# blocked at the PipeWire level: Sunshine only engages its sink-switch mechanic when all
# THREE null sinks created successfully (audio.cpp counts them), and without it the
# capture falls back to following the default - the exact leak. They are hidden in the
# app instead, and this collector is where they get marked `stream-unused`.
collect_lanes() {
  local dump labels parsed
  if ! have pw-dump; then
    printf '{"available":false,"reason":"pw-dump not installed","sinks":[],"capture":null,"duo":{"active":false,"target":null},"labels":{},"defaultSink":null}'
    return 0
  fi
  dump="$(pw-dump 2>/dev/null || true)"
  if [ -z "$dump" ]; then
    printf '{"available":false,"reason":"pw-dump did not answer (is PipeWire up?)","sinks":[],"capture":null,"duo":{"active":false,"target":null},"labels":{},"defaultSink":null}'
    return 0
  fi
  labels="$(cfg_raw audioLanes '{"alsa_output.pci-0000_01_00.1.hdmi-stereo-extra1":"TV speakers (HDMI)","alsa_output.pci-0000_01_00.1.hdmi-stereo":"Monitor speakers (LG, DP-3)","alsa_output.pci-0000_10_00.6.analog-stereo":"Headphones (rear jack)","sink-sunshine-stereo":"Moonlight stream (Mac)"}')"
  parsed="$(jq -c --argjson labels "$labels" '
    . as $all
    | [ $all[] | select(.type == "PipeWire:Interface:Node") ] as $nodes
    | [ $nodes[] | select((.info.props["media.class"] // "") == "Audio/Sink")
        | {id: .id, node: (.info.props["node.name"] // ""),
           desc: (.info.props["node.description"] // "")} ] as $sinks
    | [ $all[] | select(.type == "PipeWire:Interface:Link")
        | {out: .info["output-node-id"], inn: .info["input-node-id"]} ] as $links
    | ([ $all[] | select(.type == "PipeWire:Interface:Metadata"
                         and .props["metadata.name"] == "default")
        | .metadata // [] ] | add // []) as $meta
    | ([ $meta[] | select(.subject == 0 and .key == "default.audio.sink")
        | .value.name ][0] // null) as $def
    | ([ $nodes[] | select((.info.props["media.name"] // "") == "sunshine-record") ][0]
       // null) as $cap
    | (if $cap == null then null else
         {id: $cap.id,
          target: ($cap.info.props["target.object"] // null),
          # Any target.* metadata on the capture is a move: -1 means "follow the
          # default" (the leak), an id means parked on one specific sink.
          override: ([ $meta[] | select(.subject == $cap.id
                                        and (.key == "target.node" or .key == "target.object"))
                      | {(.key): (.value | tostring)} ] | add),
          linked: ([ $links[] | select(.inn == $cap.id) | .out ] as $outs
                   | [ $sinks[] | select(.id as $i | $outs | index($i)) | .node ] | unique)}
         | . + {isolated: ((.override == null)
                           and ((.target // "") | startswith("sink-sunshine-"))
                           and ((.linked | length) == 0 or .linked == [.target]))}
       end) as $capture
    | ([ $nodes[] | select((.info.props["node.name"] // "") == "audio-duo-out") ][0]
       // null) as $duoOut
    | (if $duoOut == null then {active: false, target: null} else
         {active: true,
          target: (([ $links[] | select(.out == $duoOut.id) | .inn ] as $inns
                    | [ $sinks[] | select(.id as $i | $inns | index($i)) | .node ])
                   + [ ($duoOut.info.props["target.object"] // empty) ]
                   | .[0] // null)}
       end) as $duo
    | {available: true, reason: null,
       defaultSink: $def, labels: $labels, capture: $capture, duo: $duo,
       sinks: [ $sinks[]
         | {id, node,
            label: ($labels[.node] // null),
            kind: (if (.node | startswith("sink-sunshine-")) then
                     (if ($capture != null and $capture.target == .node)
                         or ($capture == null and (.node | endswith("-stereo")))
                      then "stream" else "stream-unused" end)
                   else "hardware" end)} ]}
  ' <<<"$dump" 2>/dev/null || true)"
  [ -n "$parsed" ] && printf '%s' "$parsed" ||
    printf '{"available":false,"reason":"unexpected pw-dump shape","sinks":[],"capture":null,"duo":{"active":false,"target":null},"labels":{},"defaultSink":null}'
}

# Who is listening, and the dictation stack. Capture state reuses `privacy-status`
# (expansion doc D9): the endpoint-security collector the bar's privacy dot already
# runs, so this page and that dot can never disagree. The voxtype half is its three
# user units in ONE systemctl show, plus the daemon's own status JSON (model, device,
# backend). Both degrade honestly when voxtype is not on a machine.
collect_mic() {
  local capture units daemon
  capture="$(privacy-status 2>/dev/null || true)"
  jq -e . >/dev/null 2>&1 <<<"$capture" || capture='{"unavailable":true}'

  # Blocks are separated by blank lines; flush per block rather than keying on any
  # one property arriving last, because systemd does not promise property order.
  units="$(systemctl --user show voxtype voxtype-ptt-watcher voxtype-duck \
    --property=Id,ActiveState,SubState 2>/dev/null | awk '
    function flush() {
      if (unit == "") return
      out = out (out == "" ? "" : ",") \
        "{\"unit\":\"" unit "\",\"active\":\"" act "\",\"sub\":\"" sub_ "\"}"
      unit = ""; act = ""; sub_ = ""
    }
    /^Id=/          { unit = substr($0, 4) }
    /^ActiveState=/ { act = substr($0, 13) }
    /^SubState=/    { sub_ = substr($0, 10) }
    /^$/            { flush() }
    END { flush(); printf "[%s]", out }' || echo '[]')"
  jq -e . >/dev/null 2>&1 <<<"$units" || units='[]'

  jq -cn --argjson capture "$capture" --argjson units "$units" '
    {available: true, reason: null,
     capture: $capture, voxtypeUnits: $units}'
}

# The voxtype daemon's own status (model, device, backend, live state). A SEPARATE
# section because `voxtype status` was measured spawning ~45 processes of its own
# (strace, 2026-08-19) - it joins DDC in the expensive tier: read when the Microphone
# page opens, never on the poll path. The units above stay cheap and carry the health
# signal; this carries the detail.
collect_dictation() {
  local daemon='null'
  if have voxtype; then
    daemon="$(voxtype status --format json --extended 2>/dev/null || echo 'null')"
    jq -e . >/dev/null 2>&1 <<<"$daemon" || daemon='null'
  fi
  jq -cn --argjson daemon "$daemon" '
    {available: (if $daemon == null then false else true end),
     reason: (if $daemon == null then "voxtype did not answer" else null end),
     daemon: $daemon}'
}

# What connects wirelessly: BlueZ through bluetoothctl, the canonical CLI. One call
# for the adapter, one for the device list, one `info` per known device (one on this
# machine). Names are user-controlled free text and get escaped. Battery arrives as
# "Battery Percentage: 0xNN (DD)"; the decimal in parentheses is the value.
collect_bluetooth() {
  if ! have bluetoothctl; then
    printf '{"available":false,"reason":"bluetoothctl not installed","adapter":null,"devices":[]}'
    return 0
  fi
  local show adapter devices='[]' line mac name info entry
  show="$(bluetoothctl show 2>/dev/null || true)"
  if [ -z "$show" ] || [[ "$show" != *Controller* ]]; then
    printf '{"available":true,"reason":"no bluetooth adapter","adapter":null,"devices":[]}'
    return 0
  fi
  adapter="$(awk '
    function esc(s) { gsub(/\\/, "\\\\", s); gsub(/"/, "\\\"", s); return s }
    /^Controller / { addr = $2 }
    /^\tName: /         { name = esc(substr($0, 8)) }
    /^\tPowered: /      { powered = ($2 == "yes") ? "true" : "false" }
    /^\tDiscoverable: /  { disc = ($2 == "yes") ? "true" : "false" }
    /^\tPairable: /     { pair = ($2 == "yes") ? "true" : "false" }
    END { printf "{\"address\":\"%s\",\"name\":\"%s\",\"powered\":%s,\"discoverable\":%s,\"pairable\":%s}", \
      addr, name, (powered == "" ? "false" : powered), (disc == "" ? "false" : disc), (pair == "" ? "false" : pair) }
    ' <<<"$show" 2>/dev/null || echo 'null')"
  jq -e . >/dev/null 2>&1 <<<"$adapter" || adapter='null'

  local _dev mac _rest
  while IFS=' ' read -r _dev mac _rest; do
    [ "$_dev" = "Device" ] || continue
    [[ "$mac" =~ ^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$ ]] || continue
    info="$(bluetoothctl info "$mac" 2>/dev/null || true)"
    entry="$(awk -v mac="$mac" '
      function esc(s) { gsub(/\\/, "\\\\", s); gsub(/"/, "\\\"", s); return s }
      /^\tName: /      { name = esc(substr($0, 8)) }
      /^\tIcon: /      { icon = esc(substr($0, 8)) }
      /^\tPaired: /    { paired = ($2 == "yes") ? "true" : "false" }
      /^\tConnected: / { conn = ($2 == "yes") ? "true" : "false" }
      /^\tTrusted: /   { trusted = ($2 == "yes") ? "true" : "false" }
      /^\tBattery Percentage: / { if (match($0, /\([0-9]+\)$/)) battery = substr($0, RSTART + 1, RLENGTH - 2) }
      END { printf "{\"mac\":\"%s\",\"name\":\"%s\",\"icon\":\"%s\",\"paired\":%s,\"connected\":%s,\"trusted\":%s,\"battery\":%s}", \
        mac, name, icon, (paired == "" ? "false" : paired), (conn == "" ? "false" : conn), \
        (trusted == "" ? "false" : trusted), (battery == "" ? "null" : battery) }
      ' <<<"$info" 2>/dev/null || echo '')"
    jq -e . >/dev/null 2>&1 <<<"$entry" || continue
    devices="$(jq -c --argjson e "$entry" '. + [$e]' <<<"$devices")"
  done < <(bluetoothctl devices 2>/dev/null || true)

  jq -cn --argjson adapter "$adapter" --argjson devices "$devices" \
    '{available: true, reason: null, adapter: $adapter, devices: $devices}'
}

# What a font request actually turns into, read from the live system rather than from the
# NixOS source, because the whole point is catching the two disagreeing. Two independent
# things go wrong here and neither announces itself. Fontconfig can hand over a family
# nobody chose: installing a font for coverage silently moves what UNRELATED names fall
# back to, which is how Cantarell came to resolve to an Arabic UI face. And FreeType's
# rasterisation can be set in the configuration while the running session was started
# before it, so the screen keeps the old rendering with nothing reporting a problem.
#
# The aliases checked here are parsed out of /etc/fonts/local.conf, the artifact
# desktop/fonts.nix generates, rather than listed again: add a family there and it is
# checked here with no edit, and there is no second copy of the list to drift. If that
# file's shape ever changes the parse yields nothing, which grades grey rather than green.
#
# About twenty fc-match execs. Nothing it reads can change inside a session (both sources
# are /etc and a process environment), so the app reads it once at start and on page open
# rather than on the poll.
collect_typography() {
  if ! have fc-match; then
    printf '%s' '{"available":false,"reason":"fontconfig (fc-match) not on PATH","rendering":null,"stemDarkening":null,"aliases":[],"observed":[]}'
    return 0
  fi

  # A leading dash in a family name (-apple-system, the first thing the web asks for) is
  # an OPTION to fc-match without the -- guard, and that row silently leaves the sweep.
  _fc_family() { fc-match -f '%{family[0]}' -- "$1" 2>/dev/null || true; }

  # Rasterisation as a newly started app will resolve it. hintstyle, rgba and lcdfilter
  # come back as fontconfig's integer enums; the names below are fontconfig's own. The
  # trailing newline in the format is required, not cosmetic: without it `read` returns
  # non-zero at EOF and takes the whole collector down under set -e.
  local aa hint hstyle rgba lcdf autoh
  IFS='|' read -r aa hint hstyle rgba lcdf autoh < <(
    fc-match -f '%{antialias}|%{hinting}|%{hintstyle}|%{rgba}|%{lcdfilter}|%{autohint}\n' sans-serif 2>/dev/null ||
      printf '|||||\n'
  )

  # Everything this configuration places, from BOTH artifacts that place things. local.conf
  # carries the per-family aliases from desktop/fonts.nix; 52-nixos-default-fonts.conf
  # carries the generics, which are declarations too and are the ones every unstyled page
  # and every unspecified UI string lands on. Leaving the generics out would have left the
  # most-used families in the ungraded list, and a generic is MORE exposed to the ordering
  # failure this whole section exists to catch, not less: Cantarell moved because installing
  # a font for coverage reordered a fallback, and a generic is nothing but a fallback.
  #
  # One rule is an asked-for family, then a <prefer> block whose FIRST family is the
  # intended target. The two files write that shape differently - local.conf puts the whole
  # prefer on one line, the generics file spreads it over several with more than one
  # candidate - so the parser tracks whether it is inside <prefer> rather than pattern
  # matching a one-line spelling. Rule order below is load-bearing: <prefer> must open
  # before <family> reads it and close after, or the one-line form loses its target.
  local aliases
  aliases="$(
    for conf in /etc/fonts/local.conf /etc/fonts/conf.d/52-nixos-default-fonts.conf; do
      [ -r "$conf" ] || continue
      awk '
        /<alias/       { ask = ""; want = ""; inpref = 0 }
        /<prefer>/     { inpref = 1 }
        /<family>/     {
          t = $0; sub(/.*<family>/, "", t); sub(/<\/family>.*/, "", t)
          if (inpref) { if (want == "") want = t } else if (ask == "") ask = t
        }
        /<\/prefer>/   { inpref = 0 }
        /<\/alias>/    { if (ask != "" && want != "") print ask "\t" want }
      ' "$conf"
    done | while IFS=$'\t' read -r ask want; do
      [ -n "$ask" ] || continue
      printf '%s\t%s\t%s\n' "$ask" "$want" "$(_fc_family "$ask")"
    done | jq -cRn '[inputs | split("\t")
                     | {asks: .[0], wants: .[1], resolves: .[2], ok: (.[1] == .[2])}]'
  )"

  # Reported without a verdict, deliberately: the classic web-safe names this configuration
  # declares nothing for, left to fontconfig's own metric aliases and generic ordering. Four
  # of them (Arial, Georgia, Times New Roman, Courier New) land on a metric-compatible clone,
  # which is the right answer and is why no rule of ours retargets them: pages position text
  # against those metrics. The rest fall through to the sans-serif generic.
  #
  # They are here as a tripwire rather than a to-do list. An undeclared name is exactly what
  # moves silently when a font is installed for some unrelated reason, and the graded card
  # above cannot see any name this configuration never claimed.
  local observed
  observed="$(
    for f in Arial Georgia Verdana Tahoma "Trebuchet MS" "Times New Roman" "Courier New"; do
      printf '%s\t%s\n' "$f" "$(_fc_family "$f")"
    done | jq -cRn '[inputs | split("\t") | {asks: .[0], resolves: .[1]}]'
  )"

  # Declared versus live for stem darkening. Declared is the generated PAM environment,
  # what a fresh login would apply; live is niri's own environment, what every app spawned
  # from this session actually inherits. They differ exactly when a rebuild has landed
  # that the session predates, which is the state this is here to name: nothing is broken,
  # the screen simply is not showing what the configuration says.
  # DEFAULT is the form NixOS generates; OVERRIDE is the only other one pam_env accepts,
  # and reading just one would report the variable absent while it was in fact set.
  local declared session="" nipid="" pid arg1
  declared="$(sed -n 's/^FREETYPE_PROPERTIES[[:space:]]*\(DEFAULT\|OVERRIDE\)="\(.*\)"$/\2/p' /etc/pam/environment 2>/dev/null | head -1 || true)"

  # `pgrep -x niri` is NOT enough, and taking its first line is a real bug rather than a
  # tolerable race: every `niri msg` invocation is the same binary under the same process
  # name, and the event-stream followers this desktop runs are long-lived, so several are
  # matching at any moment. Their environment is whatever spawned them, which is not the
  # session's. The compositor is the one whose argv[1] is not `msg`.
  for pid in $(pgrep -x niri 2>/dev/null || true); do
    arg1="$(tr '\0' '\n' <"/proc/$pid/cmdline" 2>/dev/null | sed -n 2p || true)"
    [ "$arg1" = "msg" ] && continue
    nipid="$pid"
    break
  done
  if [ -n "$nipid" ] && [ -r "/proc/$nipid/environ" ]; then
    session="$(tr '\0' '\n' <"/proc/$nipid/environ" 2>/dev/null |
      sed -n 's/^FREETYPE_PROPERTIES=//p' | head -1 || true)"
  fi

  jq -cn --argjson aliases "$aliases" --argjson observed "$observed" \
    --arg aa "$aa" --arg hint "$hint" --arg hstyle "$hstyle" \
    --arg rgba "$rgba" --arg lcdf "$lcdf" --arg autoh "$autoh" \
    --arg declared "$declared" --arg session "$session" \
    --arg sessionKnown "$([ -n "$nipid" ] && echo true || echo false)" '
    ({"0":"hintnone","1":"hintslight","2":"hintmedium","3":"hintfull"}) as $hs |
    ({"0":"unknown","1":"rgb","2":"bgr","3":"vrgb","4":"vbgr","5":"none"}) as $rg |
    ({"0":"lcdnone","1":"lcddefault","2":"lcdlight","3":"lcdlegacy"}) as $lf |
    {available: true, reason: null,
     # NULL, not a block of falses, when the probe came back empty. Mapping an empty
     # antialias to false would print "antialiasing: off" as a fact when the truth is
     # that nothing answered, which is the false-green this app refuses everywhere else.
     rendering: (if $aa == "" then null else {
       antialias: ($aa == "True"),
       hinting: ($hint == "True"),
       hintstyle: ($hs[$hstyle] // $hstyle),
       rgba: ($rg[$rgba] // $rgba),
       lcdfilter: ($lf[$lcdf] // $lcdf),
       autohint: ($autoh == "True")
     } end),
     stemDarkening: {
       declared: (if $declared == "" then null else $declared end),
       session: (if $session == "" then null else $session end),
       sessionKnown: ($sessionKnown == "true"),
       on: ($session != ""),
       drift: (($sessionKnown == "true") and ($declared != $session))
     },
     aliases: $aliases,
     observed: $observed}'
}

# ------------------------------------------------------------------- assembly ---------

# The full snapshot, or named sections. `brightness` joins only when asked for, per the
# cost note: everything else is cheap enough to poll, DDC is not.
cmd_overview() {
  local json=false only="outputs,drm,color,warmth,streaming,audio,lanes,mic,bluetooth"
  while [ $# -gt 0 ]; do
    case "$1" in
      --json) json=true ;;
      --only)
        shift
        [ $# -gt 0 ] || die "overview: --only needs a value (e.g. outputs,streaming)"
        only="$1"
        ;;
      --ddc) only="$only,brightness" ;;
      --dictation) only="$only,dictation" ;;
      --typography) only="$only,typography" ;;
      *) die "overview: unknown flag $1" ;;
    esac
    shift
  done
  # Sections land in bash variables and merge in ONE jq, not one per section: the merge
  # jqs were a third of the overview's execve bill when it was first measured.
  local sec s_outputs=null s_drm=null s_color=null s_brightness=null s_streaming=null
  local s_audio=null s_lanes=null s_mic=null s_bluetooth=null s_dictation=null s_warmth=null
  local s_typography=null
  for sec in ${only//,/ }; do
    case "$sec" in
      outputs) s_outputs="$(collect_outputs)" ;;
      drm) s_drm="$(collect_drm)" ;;
      color) s_color="$(collect_color)" ;;
      warmth) s_warmth="$(collect_warmth)" ;;
      brightness) s_brightness="$(collect_brightness)" ;;
      streaming) s_streaming="$(collect_streaming)" ;;
      audio) s_audio="$(collect_audio)" ;;
      lanes) s_lanes="$(collect_lanes)" ;;
      mic) s_mic="$(collect_mic)" ;;
      bluetooth) s_bluetooth="$(collect_bluetooth)" ;;
      dictation) s_dictation="$(collect_dictation)" ;;
      typography) s_typography="$(collect_typography)" ;;
      *) die "overview: unknown section $sec" ;;
    esac
  done
  local out
  out="$(jq -cn --argjson o "$s_outputs" --argjson d "$s_drm" --argjson c "$s_color" \
    --argjson b "$s_brightness" --argjson s "$s_streaming" \
    --argjson a "$s_audio" --argjson la "$s_lanes" --argjson m "$s_mic" \
    --argjson bt "$s_bluetooth" \
    --argjson dic "$s_dictation" --argjson w "$s_warmth" \
    --argjson ty "$s_typography" '
    {generated: (now | todate)}
    + (if $o != null then {outputs: $o} else {} end)
    + (if $d != null then {drm: $d} else {} end)
    + (if $c != null then {color: $c} else {} end)
    + (if $w != null then {warmth: $w} else {} end)
    + (if $b != null then {brightness: $b} else {} end)
    + (if $s != null then {streaming: $s} else {} end)
    + (if $a != null then {audio: $a} else {} end)
    + (if $la != null then {lanes: $la} else {} end)
    + (if $m != null then {mic: $m} else {} end)
    + (if $bt != null then {bluetooth: $bt} else {} end)
    + (if $dic != null then {dictation: $dic} else {} end)
    + (if $ty != null then {typography: $ty} else {} end)')"
  if $json; then printf '%s\n' "$out"; else jq . <<<"$out"; fi
}

cmd_outputs() { _section_cmd outputs "$@"; }
cmd_drm() { _section_cmd drm "$@"; }
cmd_color() { _section_cmd color "$@"; }
cmd_warmth() { _section_cmd warmth "$@"; }
cmd_brightness() { _section_cmd brightness "$@"; }
cmd_streaming() { _section_cmd streaming "$@"; }
cmd_audio() { _section_cmd audio "$@"; }
cmd_lanes() { _section_cmd lanes "$@"; }
cmd_mic() { _section_cmd mic "$@"; }
cmd_bluetooth() { _section_cmd bluetooth "$@"; }
cmd_dictation() { _section_cmd dictation "$@"; }
cmd_typography() { _section_cmd typography "$@"; }

# --json selects the output shape; everything else is forwarded to the collector, which
# is how `brightness --rescan` reaches the bus discovery.
_section_cmd() {
  local sec="$1"; shift
  local json=false a
  local args=()
  for a in "$@"; do
    case "$a" in
      --json) json=true ;;
      *) args+=("$a") ;;
    esac
  done
  local out; out="$("collect_$sec" "${args[@]}")"
  if $json; then printf '%s\n' "$out"; else jq . <<<"$out"; fi
}

# One small object for the bar capsule, cheap by constitution (2026-08-17_style-guide.md: a bar widget
# needs one glyph, not a snapshot): no DDC, no drm walk, and the phase precomputed so
# the widget carries no policy. Phases, in rank order:
#   bad       sunshine failed, or capture errors in the current session
#   streaming a session is live right now (outranks the standing ambers: a live
#             session is timely, the missing plug is a known weeks-long state)
#   attention an unknown output is present, or a stream connector sits at fallback
#   idle      everything is what the config expects
cmd_barstate() {
  local outputs streaming
  outputs="$(collect_outputs)"
  streaming="$(collect_streaming)"
  local out
  out="$(jq -cn --argjson o "$outputs" --argjson s "$streaming" '
    {unknown: [$o.list[]? | select(.role == "unknown") | .name],
     fallback: [$o.list[]? | select(.fallback) | .name],
     count: ($o.list | length),
     mode: $s.mode,
     sessionActive: ($s.session.active // false),
     phase: (if ($s.service.ActiveState // "unknown") == "failed"
                or (($s.session.captureErrors // 0) > 0) then "bad"
             elif ($s.session.active // false) then "streaming"
             elif ([$o.list[]? | select(.role == "unknown" or .fallback)] | length) > 0
               then "attention"
             else "idle" end)}')"
  case "${1:-}" in
    --json) printf '%s\n' "$out" ;;
    *) jq . <<<"$out" ;;
  esac
}

# --------------------------------------------------------------------- actions --------
#
# Placement is `niri msg output`, ALWAYS session-temporary (design doc D3): nothing here
# writes config.kdl, so a bad arrangement cannot outlive a niri restart. The same safety
# property the pairing runbook leans on.

cmd_place() {
  [ $# -eq 3 ] || die "usage: device-manager place <output> <x> <y>"
  niri msg output "$1" position set "$2" "$3" || die "niri refused; is $1 connected?"
  echo "device-manager: $1 placed at $2,$3 (until niri restarts)"
}

# Snap an output against the primary's right edge, which is the only way a
# relative-pointer client (Moonlight) or the desk mouse can enter it. Top edges align
# (the primary's own y, not an assumed 0).
cmd_snap() {
  [ $# -eq 1 ] || die "usage: device-manager snap <output>"
  local primary geom edge top
  primary="$(cfg_raw primary '"DP-3"' | jq -r .)"
  [ "$1" != "$primary" ] || die "$primary is the primary; snap moves other outputs next to it"
  geom="$(niri msg -j outputs 2>/dev/null |
    jq -r --arg p "$primary" '.[$p].logical | select(. != null) | "\(.x + .width) \(.y)"' 2>/dev/null)"
  [ -n "$geom" ] || die "cannot read $primary geometry from niri"
  edge="${geom% *}"
  top="${geom#* }"
  niri msg output "$1" position set "$edge" "$top" || die "niri refused; is $1 connected?"
  echo "device-manager: $1 snapped right of $primary at $edge,$top (until niri restarts)"
}

# Return an output to its declared far-corner parking spot, out of pointer reach.
cmd_park() {
  [ $# -eq 1 ] || die "usage: device-manager park <output>"
  local spot
  spot="$(cfg_raw parking '{"DP-1":[20000,20000],"DP-2":[20000,22000]}' |
    jq -c --arg n "$1" '.[$n] // empty')"
  [ -n "$spot" ] || die "$1 has no declared parking spot (add it to the module's parking option)"
  niri msg output "$1" position set "$(jq -r '.[0]' <<<"$spot")" "$(jq -r '.[1]' <<<"$spot")" ||
    die "niri refused; is $1 connected?"
  echo "device-manager: $1 parked at $(jq -r 'join(",")' <<<"$spot")"
}

# The two DDC writers, each naming its VCP code (D2: no passthrough exists).
cmd_set_brightness() { _ddc_set 10 brightness "$@"; }
cmd_set_contrast() { _ddc_set 12 contrast "$@"; }

_ddc_set() {
  local vcp="$1" what="$2"; shift 2
  local value="" output=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --output)
        shift
        [ $# -gt 0 ] || die "--output needs a display name"
        output="$1"
        ;;
      *) value="$1" ;;
    esac
    shift
  done
  [ -n "$value" ] || die "usage: device-manager set-$what <0-100> [--output NAME]"
  case "$value" in *[!0-9]*) die "$what must be a number 0-100" ;; esac
  [ "$value" -le 100 ] || die "$what must be 0-100"
  local ddc bus
  ddc="$(cfg_raw ddcDisplays '["DP-3"]')"
  [ -n "$output" ] || output="$(jq -r '.[0] // empty' <<<"$ddc")"
  jq -e --arg n "$output" 'index($n) != null' >/dev/null 2>&1 <<<"$ddc" ||
    die "$output is not a declared DDC display (declared: $(jq -r 'join(", ")' <<<"$ddc"))"
  bus="$(_ddc_bus "$output")"
  [ -n "$bus" ] || die "no i2c bus answers on $output; try: device-manager ddc-rescan"
  ddcutil setvcp "$vcp" "$value" --bus "$bus" || die "DDC write failed on bus $bus"
  echo "device-manager: $output $what -> $value"
}

# ---- warm-layer actions ---------------------------------------------------------------
#
# ONE GAMMA CLIENT PER OUTPUT, so every engine switch is stop-then-start and never the
# reverse. Each writes the state file first, because the file is what a relogin replays:
# an engine chosen here and not written there would silently revert at the next login,
# which is the trap the old always-on night-light seed used to spring.

# First line = the engine and its default. Lines 2+ = per-output overrides
# ("<output> <r> <g> <b>"), preserved across every first-line change so switching
# engines never forgets a hand-tuned monitor - they simply lie dormant while an
# engine that cannot use them runs.
_warm_write() {
  local rest=""
  [ -r "$WARM_STATE_FILE" ] && rest="$(tail -n +2 "$WARM_STATE_FILE" 2>/dev/null || true)"
  mkdir -p "${WARM_STATE_FILE%/*}" 2>/dev/null || true
  # `if`, not `&&`: a trailing false && would make the group exit 1 and fire the
  # die below even though the write succeeded - which is exactly what happened to
  # "follow the dial" until 2026-08-21. The die must mean the redirection failed.
  {
    printf '%s\n' "$1"
    if [ -n "$rest" ]; then printf '%s\n' "$rest"; fi
  } >"$WARM_STATE_FILE" ||
    die "cannot write $WARM_STATE_FILE"
}

# Set or clear one output's override line; first line and other overrides untouched.
# An empty value clears. Connector names are [A-Za-z0-9-], so the grep needs no quoting
# gymnastics.
_warm_override() {
  local name="$1" value="$2" first="" rest=""
  if [ -r "$WARM_STATE_FILE" ]; then
    first="$(head -n1 "$WARM_STATE_FILE" | tr -d '\r')"
    rest="$(tail -n +2 "$WARM_STATE_FILE" 2>/dev/null | command grep -v "^$name " || true)"
  fi
  [ -n "$first" ] ||
    first="$(jq -r '.red + " " + .green + " " + .blue' <<<"$(_warm_ref)")"
  mkdir -p "${WARM_STATE_FILE%/*}" 2>/dev/null || true
  # `if`, not `&&`, for the same reason as _warm_write: clearing an override makes
  # the last test false, and a && would turn that into a spurious "cannot write".
  {
    printf '%s\n' "$first"
    if [ -n "$rest" ]; then printf '%s\n' "$rest"; fi
    if [ -n "$value" ]; then printf '%s %s\n' "$name" "$value"; fi
  } >"$WARM_STATE_FILE" ||
    die "cannot write $WARM_STATE_FILE"
}

# A per-output verb needs a real connector: a typo'd name would sit in the state file
# doing nothing forever, which is worse than an error now.
_warm_check_output() {
  niri msg -j outputs 2>/dev/null | jq -e --arg n "$1" 'has($n)' >/dev/null 2>&1 ||
    die "$1 is not a connected output (see: device-manager outputs)"
}

_warm_ref() {
  cfg_raw warmLayer \
    '{"enabled":false,"red":"1.0000","green":"0.7013","blue":"0.4337","nightTemp":"3144","outputDefaults":{}}'
}

# Set Noctalia's night light, live. A merge, never a rewrite: settings.json is Noctalia's
# own file and carries ~two dozen keys this tool knows nothing about. Atomic rename, and
# Noctalia reloads on the watch.
_noctalia_nightlight() {
  local want="$1" temp="$2" tmp
  [ -f "$NOCTALIA_SETTINGS" ] || {
    echo "device-manager: no Noctalia settings.json; night light left alone" >&2
    return 1
  }
  tmp="$(mktemp "$NOCTALIA_SETTINGS.XXXXXX")" || return 1
  if jq --argjson w "$want" --arg t "$temp" '
        .nightLight.enabled = $w
      | .nightLight.forced = true
      | .nightLight.autoSchedule = false
      | .nightLight.nightTemp = $t' "$NOCTALIA_SETTINGS" >"$tmp" 2>/dev/null; then
    mv "$tmp" "$NOCTALIA_SETTINGS"
    return 0
  fi
  rm -f "$tmp"
  echo "device-manager: could not merge into Noctalia settings.json" >&2
  return 1
}

# Noctalia kills wlsunset when the night light goes off, but it does so on its own file
# watch, which is not instant. Starting gamma-hold into a still-live wlsunset is the one
# way this switch fails, so wait for the process to actually go.
_wait_wlsunset_gone() {
  for _ in $(seq 1 20); do
    pgrep -x wlsunset >/dev/null 2>&1 || return 0
    sleep 0.2
  done
  return 1
}

# Clear every gamma-hold, managed or not, before anything else takes the ramps. The unit
# goes down cleanly; a hand-started one-off is signalled, because whether a second client
# can take gamma control from the first is compositor POLICY - the protocol allows both
# "the newcomer fails" and "control transfers and the incumbent fails" - and a handover
# that depends on which reading niri implements is not a handover. Ramps revert on exit,
# so this costs one unwarmed frame.
_gamma_release() {
  systemctl --user stop gamma-hold 2>/dev/null || true
  pkill -x gamma-hold 2>/dev/null || true
}

cmd_warmth_engine() {
  local engine="${1:-}" ref temp mult state
  ref="$(_warm_ref)"
  temp="$(jq -r '.nightTemp' <<<"$ref")"
  case "$engine" in
    gamma-hold)
      # Keep whatever multipliers the file already names; switching engines is not a
      # reason to lose a hand-tuned white.
      state=""
      [ -r "$WARM_STATE_FILE" ] && state="$(head -n1 "$WARM_STATE_FILE" | tr -d '\r')"
      case "$state" in
        "" | off | night-light*) mult="$(jq -r '.red + " " + .green + " " + .blue' <<<"$ref")" ;;
        *) mult="$state" ;;
      esac
      _warm_write "$mult"
      _noctalia_nightlight false "$temp" || true
      _wait_wlsunset_gone ||
        echo "device-manager: wlsunset is still up; gamma-hold will retry until it lets go of the ramps" >&2
      _gamma_release
      systemctl --user start gamma-hold ||
        die "gamma-hold unit did not start; is my.desktop.niri.warmLayer.enable on in this generation?"
      echo "device-manager: warm layer -> gamma-hold $mult"
      ;;
    night-light)
      # The temperature the file already carries wins over the declared default, same
      # reason as the multipliers above.
      state=""
      [ -r "$WARM_STATE_FILE" ] && state="$(head -n1 "$WARM_STATE_FILE" | tr -d '\r')"
      case "$state" in
        "night-light "*) temp="${state#night-light }" ;;
      esac
      _warm_write "night-light $temp"
      _gamma_release
      _noctalia_nightlight true "$temp" || die "could not enable Noctalia's night light"
      echo "device-manager: warm layer -> night light, wlsunset input ${temp}K (nominal; ~$((temp - 350))K on glass)"
      ;;
    off)
      _warm_write off
      _gamma_release
      _noctalia_nightlight false "$temp" || true
      echo "device-manager: warm layer -> off (the calibrated base alone)"
      ;;
    "") cmd_warmth; return 0 ;;
    *) die "usage: device-manager warmth-engine <gamma-hold|night-light|off>" ;;
  esac
}

# Per-channel multipliers, the two-axis dial. Bounded [0.05, 1.0] per channel: above 1 the
# ramp clips and below 0.05 the screen is effectively black, and this value survives a
# relogin, so an unusable one would need a TTY and a text editor to undo.
cmd_warmth_set() {
  local out=""
  if [ "${1:-}" = "--output" ]; then
    out="${2:-}"
    [ -n "$out" ] || die "--output needs a connector name"
    shift 2
  fi
  [ $# -eq 3 ] || die "usage: device-manager warmth-set [--output NAME] <red> <green> <blue>   (each 0.05-1.0)"
  local v
  for v in "$@"; do
    case "$v" in
      *[!0-9.]* | "" | *.*.*) die "multipliers are decimals like 0.7013, not '$v'" ;;
    esac
    awk -v x="$v" 'BEGIN { exit !(x + 0 >= 0.05 && x + 0 <= 1.0) }' ||
      die "$v is outside 0.05-1.0: above one the ramp clips, below 0.05 the screen is effectively black, and this value survives a relogin"
  done
  if [ -n "$out" ]; then
    _warm_check_output "$out"
    # A per-output value means nothing to wlsunset and nothing when the layer is off,
    # and silently storing it for later would be a setting that lies about the screen.
    local state=""
    [ -r "$WARM_STATE_FILE" ] && state="$(head -n1 "$WARM_STATE_FILE" | tr -d '\r')"
    case "$state" in
      off | "off "* | night-light | "night-light "*)
        die "per-output warmth needs the gamma-hold engine; run: device-manager warmth-engine gamma-hold" ;;
    esac
    _warm_override "$out" "$1 $2 $3"
  else
    _warm_write "$1 $2 $3"
  fi
  local temp
  temp="$(jq -r '.nightTemp' <<<"$(_warm_ref)")"
  _noctalia_nightlight false "$temp" || true
  _wait_wlsunset_gone || true
  _gamma_release
  systemctl --user start gamma-hold ||
    die "gamma-hold unit did not start; is my.desktop.niri.warmLayer.enable on in this generation?"
  echo "device-manager: warm layer -> gamma-hold${out:+ [$out]} $1 $2 $3"
}

# Back to the meter-derived white. The values come from the declared configuration, not
# from a constant in this script, so the module stays the one place they are written down.
cmd_warmth_reset() {
  if [ "${1:-}" = "--output" ]; then
    local name="${2:-}"
    [ -n "$name" ] || die "usage: device-manager warmth-reset [--output NAME]"
    _warm_override "$name" ""
    _gamma_release
    systemctl --user start gamma-hold || true
    echo "device-manager: $name follows the default warmth again"
    return 0
  fi
  local ref
  ref="$(_warm_ref)"
  cmd_warmth_set "$(jq -r .red <<<"$ref")" "$(jq -r .green <<<"$ref")" "$(jq -r .blue <<<"$ref")"
}

# The one dial, f.lux-speed: level% slides every channel along the measured curve by
# raising each reference multiplier to the level/100 power. Exponentiation commutes
# through the ramp encoding, so the hue path holds at every level — the same warm, never
# the green cast the temperature dial had. 0 is the calibrated base (engine off), 100 IS
# the meter-exact lived white, above 100 extrapolates warmer along the same path, capped
# at 125 where the blue floor starts to matter. The per-channel dials stay for tint work;
# this is the control for "a bit warmer" said at speed.
cmd_warmth_level() {
  local out=""
  if [ "${1:-}" = "--output" ]; then
    out="${2:-}"
    [ -n "$out" ] || die "--output needs a connector name"
    shift 2
  fi
  local pct="${1:-}" r g b
  case "$pct" in
    "" | *[!0-9]*) die "usage: device-manager warmth-level [--output NAME] <0-125>   (100 = the measured lived white)" ;;
  esac
  [ "$pct" -le 125 ] || die "$pct is past 125; beyond that the curve leaves the validated range"
  if [ "$pct" -eq 0 ]; then
    if [ -n "$out" ]; then
      # Level 0 on one output means "this monitor unwarmed", not "kill the layer":
      # identity multipliers, engine untouched.
      cmd_warmth_set --output "$out" 1.0 1.0 1.0
    else
      cmd_warmth_engine off
    fi
    return 0
  fi
  read -r r g b <<<"$(jq -r '.red + " " + .green + " " + .blue' <<<"$(_warm_ref)" |
    awk -v t="$pct" '{ printf "%.4f %.4f %.4f", ($1 + 0) ^ (t / 100), ($2 + 0) ^ (t / 100), ($3 + 0) ^ (t / 100) }')"
  if [ -n "$out" ]; then
    cmd_warmth_set --output "$out" "$r" "$g" "$b"
  else
    cmd_warmth_set "$r" "$g" "$b"
  fi
}

# The night-light engine's one dial. Kelvin here is wlsunset INPUT: nominal, and about
# 300-400K above what the glass actually shows at the warm end.
cmd_warmth_temp() {
  local temp="${1:-}"
  case "$temp" in
    "" | *[!0-9]*) die "usage: device-manager warmth-temp <kelvin>   (1000-10000)" ;;
  esac
  [ "$temp" -ge 1000 ] && [ "$temp" -le 10000 ] ||
    die "$temp K is outside wlsunset's useful range (1000-10000)"
  local state=""
  [ -r "$WARM_STATE_FILE" ] && state="$(head -n1 "$WARM_STATE_FILE" | tr -d '\r')"
  case "$state" in
    night-light*)
      _warm_write "night-light $temp"
      _noctalia_nightlight true "$temp" || die "could not write Noctalia's night light"
      echo "device-manager: night light -> ${temp}K input (~$((temp - 350))K on glass)"
      ;;
    *)
      # Refused rather than stored. The state file carries one engine and its parameters,
      # so a temperature set while gamma-hold owns the ramps would live only in Noctalia's
      # settings and be overwritten by the login sync - a setting that silently forgets
      # itself is worse than one that says no.
      die "the night light is not the current engine; run: device-manager warmth-engine night-light"
      ;;
  esac
}

# Switch the clamp mode file and re-arm scanout. Writing the file alone changes nothing
# until niri's next apply, which is the exact trap behind the "zero change" scare; the
# revive oneshot's off/on cycle is the lever that forces a real modeset, at the cost of
# one short blink. --no-apply writes the file and leaves the blink for next login.
cmd_color_mode() {
  local mode="" apply=true
  while [ $# -gt 0 ]; do
    case "$1" in
      --no-apply) apply=false ;;
      *) mode="$1" ;;
    esac
    shift
  done
  case "$mode" in
    clamp | off) ;;
    warm)
      # Warmth carried by the CTM instead of a gamma ramp. The matrix comes from
      # ~/.config/niri/srgb-clamp-matrix if present, otherwise the constants in the patch.
      # Nothing else in this tool drives it, so say where it lives.
      echo "device-manager: warm takes its matrix from srgb-clamp-matrix (or the patch's built-in)" >&2 ;;
    clamp-plane | ctm-swap | degamma-invert | plane-degamma-invert | regamma-invert)
      echo "device-manager: $mode is a per-stage probe mode (diagnostics, not daily use)" >&2 ;;
    "") # no argument: report
      cmd_color; return 0 ;;
    *) die "unknown mode: $mode (clamp, warm, off, or a probe mode)" ;;
  esac
  printf '%s\n' "$mode" >"$CLAMP_MODE_FILE"
  echo "device-manager: srgb-clamp-mode -> $mode"
  if $apply; then
    systemctl --user restart niri-srgb-scanout-revive 2>/dev/null &&
      echo "device-manager: re-armed scanout (the blink was the modeset)" ||
      echo "device-manager: revive unit not available; mode applies at next login" >&2
  else
    echo "device-manager: not applied; takes effect at niri's next surface apply"
  fi
}

# The plug-day switch (see the pairing runbook): flip sunshine.conf between the DP-3 mirror
# and the DP-2 dedicated desktop. Exactly two lines differ between the variants;
# flipping to the mirror also re-parks DP-2 since no prep command will. Asks first -
# this restarts Sunshine and drops any live session - and the DP-2 direction is gated
# on the connector actually carrying its real mode, because the gate has to live HERE
# (the CLI-first rule, 2026-08-17_style-guide.md), not only behind the app's disabled button: flipping to a fallback DP-2
# ships a 512x384-logical smear, seen live.
cmd_stream_output() {
  local target="" yes=false
  while [ $# -gt 0 ]; do
    case "$1" in
      --yes) yes=true ;;
      *) target="$1" ;;
    esac
    shift
  done
  case "$target" in
    DP-2 | DP-3) ;;
    *) die "usage: device-manager stream-output <DP-2|DP-3> [--yes]" ;;
  esac
  [ -w "$SUNSHINE_CONF" ] || die "no writable $SUNSHINE_CONF"
  if [ "$target" = "DP-2" ]; then
    local fb
    fb="$(collect_outputs | jq -r '.list[]? | select(.name == "DP-2") | .fallback' 2>/dev/null || true)"
    [ "$fb" = "false" ] ||
      die "DP-2 is at its no-EDID fallback (or absent): the dummy plug is not seated, and a session on it is a tiny smeared desktop. Seat the plug first (see the pairing runbook)."
  fi
  if ! $yes; then
    printf 'Flip the stream to %s and restart Sunshine (drops any live session)? [y/N] ' "$target"
    read -r a
    case "$a" in y | Y) ;; *) die "aborted" ;; esac
  fi
  local prep
  if [ "$target" = "DP-2" ]; then
    # The room's physical order, MacBook / LG / TV left to right: the stream output
    # takes the spot adjacent to DP-3's left edge, and the undo re-parks it. Must match
    # sunshine.conf and the config.kdl blocks (the resting coordinates repeat in all
    # three; the pairing runbook is the ledger).
    # The stream-gate entry runs first: while DP-2 is mid-blink or at its fallback the
    # session is refused, not pointed at the first monitor.
    #
    # NOTHING here moves the TV, and that is the fix for a hotplug race, not a
    # simplification (2026-08-26). It used to slide the TV from DP-3's left edge one
    # slot further left to clear this spot, which holds only if the TV is attached when
    # the session STARTS: power it on mid-session and niri applies the config.kdl
    # position against a stream output already parked there, sees the overlap, and
    # silently auto-places the TV somewhere else entirely. config.kdl now rests the TV
    # on DP-3's RIGHT edge, so the two never contend and neither has to move.
    prep='[{"do":"/run/current-system/sw/bin/device-manager stream-gate DP-2"},{"do":"/run/current-system/sw/bin/niri msg output DP-2 position set -- -1728 161","undo":"/run/current-system/sw/bin/niri msg output DP-2 position set 20000 22000"}]'
  else
    prep='[]'
  fi
  # Rewrite by filter-and-append rather than sed: it treats the replacement as a
  # literal (the prep JSON is full of sed-hostile characters waiting to happen), and
  # a conf that LACKS either line - the post-config-reset state - gets it back
  # instead of a silent no-op. Everything else Sunshine wrote stays as it wrote it;
  # Sunshine does not care about key order.
  local tmp
  tmp="$(mktemp "$SUNSHINE_CONF.XXXXXX")"
  grep -v -e '^output_name = ' -e '^global_prep_cmd = ' "$SUNSHINE_CONF" >"$tmp" || true
  {
    echo "output_name = $target"
    echo "global_prep_cmd = $prep"
  } >>"$tmp"
  mv "$tmp" "$SUNSHINE_CONF"
  if [ "$target" = "DP-3" ]; then
    # The emptied prep never runs an undo, so a session that died mid-stream leaves
    # the stream output sitting adjacent to DP-3; put it back. The TV needs no such
    # repair since 2026-08-26 — the prep no longer moves it.
    cmd_park DP-2 >/dev/null 2>&1 || true
  fi
  systemctl --user restart sunshine
  echo "device-manager: streaming $target ($([ "$target" = DP-3 ] && echo mirror || echo 'dedicated desktop')), sunshine restarted"
}

# Session-start gate, the first entry of the DP-2 prep list (cmd_stream_output writes
# it). Sunshine picks its capture monitor at client-connect, and when the named output is
# momentarily absent it falls back to the FIRST Wayland monitor - DP-1, the parking
# output - and streams the hidden-desktop junkyard until restarted. Seen 2026-08-22: a
# Moonlight connect landed mid-modeset while rebuild switches were blinking the
# connectors, and the stale pick then lived inside the long-running process. Waiting out
# the blink turns that into a slightly slower connect; a genuinely absent or
# fallback-mode plug becomes a refused session, because a non-zero prep exit makes
# sunshine abort the launch (the message lands in its journal). Reuses collect_outputs'
# fallback flag so "real mode" stays defined in exactly one place.
cmd_stream_gate() {
  local name="${1:-}" fb
  [ -n "$name" ] || die "usage: device-manager stream-gate <output>"
  for _ in $(seq 1 20); do
    fb="$(collect_outputs | jq -r --arg n "$name"       '.list[]? | select(.name == $n) | .fallback' 2>/dev/null || true)"
    [ "$fb" = "false" ] && return 0
    sleep 0.5
  done
  die "$name absent or at its no-EDID fallback after 10s; refusing the session so sunshine cannot fall back to the parking output (reseat the plug, or just reconnect if an output blink was in progress)"
}

cmd_stream_restart() {
  systemctl --user restart sunshine && echo "device-manager: sunshine restarted"
}

# ---- audio actions -------------------------------------------------------------------
#
# All through wpctl, the WirePlumber CLI. Volume is bounded 0-100 (expansion doc D10):
# wpctl happily amplifies past unity, and boosting past 100% is a pavucontrol decision,
# made in the tool that shows the headroom.

# Resolve --id or fall back to the WirePlumber default for the given class.
_wp_target() {
  local id="$1" class="$2"
  [ -n "$id" ] && printf '%s' "$id" || printf '@DEFAULT_AUDIO_%s@' "$class"
}

_wp_volume() {
  local class="$1" what="$2"; shift 2
  local value="" id=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --id)
        shift
        [ $# -gt 0 ] || die "--id needs a wpctl object id"
        id="$1"
        ;;
      *) value="$1" ;;
    esac
    shift
  done
  [ -n "$value" ] || die "usage: device-manager set-$what <0-100> [--id N]"
  case "$value" in *[!0-9]*) die "$what must be a number 0-100" ;; esac
  [ "$value" -le 100 ] || die "$what is capped at 100 here; louder is a pavucontrol decision (mixer)"
  wpctl set-volume "$(_wp_target "$id" "$class")" "$value%" || die "wpctl refused; is PipeWire up?"
  echo "device-manager: $what -> $value%"
}

cmd_set_volume() { _wp_volume SINK volume "$@"; }
cmd_set_mic_volume() { _wp_volume SOURCE mic-volume "$@"; }

_wp_mute() {
  local class="$1" label="$2"; shift 2
  local id=""
  if [ "${1:-}" = "--id" ]; then
    shift
    [ $# -gt 0 ] || die "--id needs a wpctl object id"
    id="$1"
  fi
  wpctl set-mute "$(_wp_target "$id" "$class")" toggle || die "wpctl refused; is PipeWire up?"
  echo "device-manager: $label mute toggled"
}

cmd_mute() { _wp_mute SINK sink "$@"; }
cmd_mic_mute() { _wp_mute SOURCE mic "$@"; }

cmd_default_sink() {
  [ $# -eq 1 ] || die "usage: device-manager default-sink <id>"
  case "$1" in *[!0-9]*) die "the id is the number wpctl status shows" ;; esac
  wpctl set-default "$1" || die "wpctl refused id $1"
  echo "device-manager: default sink -> $1"
}

cmd_default_source() {
  [ $# -eq 1 ] || die "usage: device-manager default-source <id>"
  case "$1" in *[!0-9]*) die "the id is the number wpctl status shows" ;; esac
  wpctl set-default "$1" || die "wpctl refused id $1"
  echo "device-manager: default source -> $1"
}

cmd_mixer() {
  pavucontrol >/dev/null 2>&1 &
  echo "device-manager: pavucontrol opening (the canonical PipeWire mixer)"
}

# The second lane: mirror whatever the default sink plays onto ONE more sink, so two
# lanes carry sound at once (the room and the stream, typically). A deliberate manual
# act every time: a transient user unit (audio-duo) running pw-loopback, gone at
# `duo off` or logout, never remembered across sessions.
#
# The tap is on the default sink's MONITOR with no pinned target, so it follows every
# later lane change; the playback side is pinned to the chosen sink and refuses to
# reconnect (a vanished target - the stream sink at session end - must strand the
# mirror, not fall back onto the default and double it). Monitors tap upstream of the
# sink's own volume, so each lane keeps its own independent dial. Both ends opt out of
# WirePlumber's stream-restore: a remembered move on this plumbing would be exactly the
# stray-metadata failure the lanes collector exists to catch.
cmd_duo() {
  local target="${1:-}"
  case "$target" in
    "")
      collect_lanes | jq -r '
        if .available == false then "device-manager: lanes unavailable: " + (.reason // "?")
        elif .duo.active then "device-manager: second lane -> " + (.duo.target // "?") + " (mirroring the default sink)"
        else "device-manager: second lane off" end'
      return 0
      ;;
    off)
      systemctl --user stop audio-duo 2>/dev/null || true
      echo "device-manager: second lane off"
      return 0
      ;;
  esac
  local dump node def
  dump="$(pw-dump 2>/dev/null || true)"
  [ -n "$dump" ] || die "pw-dump did not answer; is PipeWire up?"
  case "$target" in
    *[!0-9]*)
      node="$(jq -r --arg n "$target" '
        [ .[] | select((.info.props["media.class"] // "") == "Audio/Sink"
                       and .info.props["node.name"] == $n) ][0].info.props["node.name"] // empty' <<<"$dump")"
      ;;
    *)
      node="$(jq -r --argjson id "$target" '
        [ .[] | select(.id == $id and (.info.props["media.class"] // "") == "Audio/Sink")
        ][0].info.props["node.name"] // empty' <<<"$dump")"
      ;;
  esac
  [ -n "$node" ] || die "$target is not an audio sink (id or node name; see: device-manager audio, lanes)"
  def="$(jq -r '
    [ .[] | select(.type == "PipeWire:Interface:Metadata" and .props["metadata.name"] == "default")
    | .metadata[]? | select(.subject == 0 and .key == "default.audio.sink") | .value.name
    ][0] // empty' <<<"$dump")"
  [ "$node" != "$def" ] ||
    die "$node is the default sink; the second lane mirrors the default, so this would double it. Pick the other lane (or just make this one default)."
  # Replace, not refuse: asking for a new second lane means the old one is done.
  systemctl --user stop audio-duo 2>/dev/null || true
  systemd-run --user --collect --unit=audio-duo -- \
    "$(command -v pw-loopback)" -n audio-duo \
    --capture-props '{ stream.capture.sink = true, node.name = "audio-duo-tap", node.description = "Second lane tap", state.restore-target = false, state.restore-props = false }' \
    --playback-props "{ target.object = \"$node\", node.name = \"audio-duo-out\", node.description = \"Second lane\", node.dont-reconnect = true, state.restore-target = false, state.restore-props = false }" \
    >/dev/null 2>&1 || die "systemd-run could not start the audio-duo unit"
  echo "device-manager: second lane -> $node (mirrors the default sink until 'duo off' or logout)"
}

# Undo a moved Sunshine capture. Deleting the stream's target metadata hands the
# decision back to the node's own pin (target.object = its stream sink), which
# WirePlumber then re-links - isolation restored without touching the session. The
# move this undoes is runtime-only and dies with the stream, so a reconnect fixes it
# too; this is the no-reconnect path.
cmd_stream_repin() {
  local id
  id="$(pw-dump 2>/dev/null |
    jq -r '[ .[] | select((.info.props["media.name"] // "") == "sunshine-record") ][0].id // empty' || true)"
  [ -n "$id" ] || die "no Sunshine capture stream is live (nothing to repin; it exists only during a Moonlight session)"
  pw-metadata -d "$id" target.node >/dev/null 2>&1 || true
  pw-metadata -d "$id" target.object >/dev/null 2>&1 || true
  echo "device-manager: sunshine capture repinned to its own stream sink (target metadata cleared)"
}

# ---- microphone / voxtype actions ----------------------------------------------------

cmd_voxtype_restart() {
  systemctl --user restart voxtype voxtype-ptt-watcher voxtype-duck ||
    die "restart failed; are the voxtype units on this machine?"
  echo "device-manager: voxtype stack restarted (daemon, ptt watcher, ducking)"
}

# The TUI wants a real terminal; from the app this goes through term().
cmd_voxtype_config() {
  have voxtype || die "voxtype not on PATH"
  exec voxtype configure
}

# ---- bluetooth actions ---------------------------------------------------------------

_bt_mac() {
  [[ "$1" =~ ^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$ ]] || die "$1 is not a MAC address"
}

cmd_bt_power() {
  case "${1:-}" in
    on | off) bluetoothctl power "$1" >/dev/null || die "bluetoothctl refused" ;;
    *) die "usage: device-manager bt-power <on|off>" ;;
  esac
  echo "device-manager: bluetooth power $1"
}

cmd_bt_connect() {
  [ $# -eq 1 ] || die "usage: device-manager bt-connect <mac>"
  _bt_mac "$1"
  bluetoothctl connect "$1" || die "connect failed; is the device awake and in range?"
}

cmd_bt_disconnect() {
  [ $# -eq 1 ] || die "usage: device-manager bt-disconnect <mac>"
  _bt_mac "$1"
  bluetoothctl disconnect "$1" || die "disconnect failed"
}

cmd_bt_gui() {
  blueman-manager >/dev/null 2>&1 &
  echo "device-manager: blueman-manager opening (the canonical BlueZ manager)"
}

cmd_webui() {
  xdg-open https://localhost:47990 >/dev/null 2>&1 &
  echo "device-manager: web UI opening (self-signed cert; the browser will object)"
}

cmd_gui() {
  have qs || die "quickshell (qs) not on PATH; is my.desktop.deviceManager wired and switched?"
  # Quickshell's own instance registry, not pgrep: `pgrep -f` matches any shell that
  # merely MENTIONS the command line, including the one running this check.
  if qs -c device-manager list 2>/dev/null | grep -q 'Process ID:'; then
    local id=""
    if have niri; then
      id="$(niri msg --json windows 2>/dev/null |
        jq -r 'first(.[] | select(.app_id == "org.quickshell" and .title == "Device Manager") | .id) // empty' 2>/dev/null || true)"
    fi
    if [ -n "$id" ]; then
      niri msg action focus-window --id "$id" >/dev/null 2>&1 || true
      echo "device-manager: already open (raised)"
    else
      echo "device-manager: already running"
    fi
    return 0
  fi
  exec qs -c device-manager
}
