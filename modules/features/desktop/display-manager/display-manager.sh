# Display Manager: collectors and actions. The brain behind the app
# (subsystems/app-design/quickshell/2026-08-17_style-guide.md: the CLI owns everything, the GUI is
# a face). Composed by display-manager.nix with main.sh (usage + dispatch) appended last,
# so every cmd_* below is defined by the time its case runs.
#
# The question this tool answers is "what is going on with my displays", which
# subsystems/display-management/2026-08-18_display-manager-design.md opens by observing
# took four different shells to answer the night the TV became a fourth output. The
# inputs: niri's IPC for what the compositor believes, /sys/class/drm for what the
# hardware believes (the two disagree exactly when something is wrong), the srgb-clamp
# runtime mode file, DDC for panel brightness, and Sunshine's service/conf/log triple for
# who else is watching.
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
# DDC IS BRIGHTNESS AND CONTRAST ONLY, BY CONSTRUCTION (design doc D2). DDC *color*
# writes on the LG do not commit and corrupt the panel state until a modeset (found
# during calibration). There is deliberately no generic setvcp passthrough
# in this file; the two cmd_set_* below name their VCP codes and nothing else can.

DM_CONFIG=/etc/display-manager/config.json
CLAMP_MODE_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/niri/srgb-clamp-mode"
SUNSHINE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/sunshine"
SUNSHINE_CONF="$SUNSHINE_DIR/sunshine.conf"
SUNSHINE_LOG="$SUNSHINE_DIR/sunshine.log"
SUNSHINE_STATE="$SUNSHINE_DIR/sunshine_state.json"

die() {
  echo "display-manager: $*" >&2
  exit 1
}

have() { command -v "$1" >/dev/null 2>&1; }

# Declared config, rendered from the nix options by display-manager.nix so the tool and
# the configuration cannot disagree (same shape as /etc/airlock/config.json). Absent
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
  roles="$(cfg_raw roles '{"DP-3":"primary","DP-1":"parking","DP-2":"stream"}')"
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
       role: ($roles[.name] // "unknown"),
       fallback: (($exp[.name] // null) as $e
                  | if $e == null or .current_mode == null then false
                    else (.modes[.current_mode]
                          | (.width != $e[0] or .height != $e[1]))
                    end)
     }]}' <<<"$raw" 2>/dev/null ||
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
  local mode="absent" enabled unit
  if [ -r "$CLAMP_MODE_FILE" ]; then
    mode="$(<"$CLAMP_MODE_FILE")"
    mode="${mode//[$' \t\r\n']/}"
  fi
  enabled="$(cfg_raw clampEnabled 'false')"
  unit="$(systemctl --user show niri-srgb-scanout-revive \
    --property=ActiveState,SubState,Result,ExecMainExitTimestamp 2>/dev/null |
    jq -cRn '[inputs | split("=") | {(.[0]): (.[1:] | join("="))}] | add' || echo 'null')"
  jq -cn --arg mode "$mode" --argjson enabled "$enabled" --argjson unit "$unit" '
    {available: true, reason: null,
     moduleEnabled: $enabled,
     modeFile: $mode,
     effective: (if $enabled == false then "module-off"
                 elif $mode == "absent" then "clamp" else $mode end),
     revive: $unit}'
}

# DDC brightness and contrast for the displays declared to answer it (the LG on bus 8;
# the VIZIO does not answer DDC at all and is reported unsupported by its absence from
# the config, not probed - probing a mute display costs seconds of I2C retries).
# THE EXPENSIVE COLLECTOR: not part of the default overview, see the cost note up top.
collect_brightness() {
  local ddc entry name bus out b c
  ddc="$(cfg_raw ddcDisplays '{"DP-3":8}')"
  if ! have ddcutil; then
    printf '{"available":false,"reason":"ddcutil not installed","list":[]}'
    return 0
  fi
  local list='[]'
  while IFS=$'\t' read -r name bus; do
    [ -n "$name" ] || continue
    out="$(ddcutil getvcp 10 12 --bus "$bus" --brief 2>/dev/null || true)"
    b="$(awk '$2 == "10" {print $4"\t"$5}' <<<"$out")"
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
  done < <(jq -r 'to_entries[] | "\(.key)\t\(.value)"' <<<"$ddc")
  jq -cn --argjson l "$list" '{available: true, reason: null, list: $l}'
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

# ------------------------------------------------------------------- assembly ---------

# The full snapshot, or named sections. `brightness` joins only when asked for, per the
# cost note: everything else is cheap enough to poll, DDC is not.
cmd_overview() {
  local json=false only="outputs,drm,color,streaming"
  while [ $# -gt 0 ]; do
    case "$1" in
      --json) json=true ;;
      --only)
        shift
        [ $# -gt 0 ] || die "overview: --only needs a value (e.g. outputs,streaming)"
        only="$1"
        ;;
      --ddc) only="$only,brightness" ;;
      *) die "overview: unknown flag $1" ;;
    esac
    shift
  done
  # Sections land in bash variables and merge in ONE jq, not one per section: the merge
  # jqs were a third of the overview's execve bill when it was first measured.
  local sec s_outputs=null s_drm=null s_color=null s_brightness=null s_streaming=null
  for sec in ${only//,/ }; do
    case "$sec" in
      outputs) s_outputs="$(collect_outputs)" ;;
      drm) s_drm="$(collect_drm)" ;;
      color) s_color="$(collect_color)" ;;
      brightness) s_brightness="$(collect_brightness)" ;;
      streaming) s_streaming="$(collect_streaming)" ;;
      *) die "overview: unknown section $sec" ;;
    esac
  done
  local out
  out="$(jq -cn --argjson o "$s_outputs" --argjson d "$s_drm" --argjson c "$s_color" \
    --argjson b "$s_brightness" --argjson s "$s_streaming" '
    {generated: (now | todate)}
    + (if $o != null then {outputs: $o} else {} end)
    + (if $d != null then {drm: $d} else {} end)
    + (if $c != null then {color: $c} else {} end)
    + (if $b != null then {brightness: $b} else {} end)
    + (if $s != null then {streaming: $s} else {} end)')"
  if $json; then printf '%s\n' "$out"; else jq . <<<"$out"; fi
}

cmd_outputs() { _section_cmd outputs "$@"; }
cmd_drm() { _section_cmd drm "$@"; }
cmd_color() { _section_cmd color "$@"; }
cmd_brightness() { _section_cmd brightness "$@"; }
cmd_streaming() { _section_cmd streaming "$@"; }

_section_cmd() {
  local sec="$1"; shift
  local out; out="$("collect_$sec")"
  case "${1:-}" in
    --json) printf '%s\n' "$out" ;;
    *) jq . <<<"$out" ;;
  esac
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
  [ $# -eq 3 ] || die "usage: display-manager place <output> <x> <y>"
  niri msg output "$1" position set "$2" "$3" || die "niri refused; is $1 connected?"
  echo "display-manager: $1 placed at $2,$3 (until niri restarts)"
}

# Snap an output against the primary's right edge, which is the only way a
# relative-pointer client (Moonlight) or the desk mouse can enter it. Top edges align
# (the primary's own y, not an assumed 0).
cmd_snap() {
  [ $# -eq 1 ] || die "usage: display-manager snap <output>"
  local primary geom edge top
  primary="$(cfg_raw primary '"DP-3"' | jq -r .)"
  [ "$1" != "$primary" ] || die "$primary is the primary; snap moves other outputs next to it"
  geom="$(niri msg -j outputs 2>/dev/null |
    jq -r --arg p "$primary" '.[$p].logical | select(. != null) | "\(.x + .width) \(.y)"' 2>/dev/null)"
  [ -n "$geom" ] || die "cannot read $primary geometry from niri"
  edge="${geom% *}"
  top="${geom#* }"
  niri msg output "$1" position set "$edge" "$top" || die "niri refused; is $1 connected?"
  echo "display-manager: $1 snapped right of $primary at $edge,$top (until niri restarts)"
}

# Return an output to its declared far-corner parking spot, out of pointer reach.
cmd_park() {
  [ $# -eq 1 ] || die "usage: display-manager park <output>"
  local spot
  spot="$(cfg_raw parking '{"DP-1":[20000,20000],"DP-2":[20000,22000]}' |
    jq -c --arg n "$1" '.[$n] // empty')"
  [ -n "$spot" ] || die "$1 has no declared parking spot (add it to the module's parking option)"
  niri msg output "$1" position set "$(jq -r '.[0]' <<<"$spot")" "$(jq -r '.[1]' <<<"$spot")" ||
    die "niri refused; is $1 connected?"
  echo "display-manager: $1 parked at $(jq -r 'join(",")' <<<"$spot")"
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
  [ -n "$value" ] || die "usage: display-manager set-$what <0-100> [--output NAME]"
  case "$value" in *[!0-9]*) die "$what must be a number 0-100" ;; esac
  [ "$value" -le 100 ] || die "$what must be 0-100"
  local ddc bus
  ddc="$(cfg_raw ddcDisplays '{"DP-3":8}')"
  [ -n "$output" ] || output="$(jq -r 'keys[0]' <<<"$ddc")"
  bus="$(jq -r --arg n "$output" '.[$n] // empty' <<<"$ddc")"
  [ -n "$bus" ] || die "$output is not a DDC display (declared: $(jq -r 'keys | join(", ")' <<<"$ddc"))"
  ddcutil setvcp "$vcp" "$value" --bus "$bus" || die "DDC write failed on bus $bus"
  echo "display-manager: $output $what -> $value"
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
    clamp-plane | ctm-swap | degamma-invert | plane-degamma-invert | regamma-invert)
      echo "display-manager: $mode is a per-stage probe mode (diagnostics, not daily use)" >&2 ;;
    "") # no argument: report
      cmd_color; return 0 ;;
    *) die "unknown mode: $mode (clamp, off, or a probe mode)" ;;
  esac
  printf '%s\n' "$mode" >"$CLAMP_MODE_FILE"
  echo "display-manager: srgb-clamp-mode -> $mode"
  if $apply; then
    systemctl --user restart niri-srgb-scanout-revive 2>/dev/null &&
      echo "display-manager: re-armed scanout (the blink was the modeset)" ||
      echo "display-manager: revive unit not available; mode applies at next login" >&2
  else
    echo "display-manager: not applied; takes effect at niri's next surface apply"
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
    *) die "usage: display-manager stream-output <DP-2|DP-3> [--yes]" ;;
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
    prep='[{"do":"/run/current-system/sw/bin/niri msg output DP-2 position set 2560 0","undo":"/run/current-system/sw/bin/niri msg output DP-2 position set 20000 22000"}]'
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
  [ "$target" = "DP-3" ] && cmd_park DP-2 >/dev/null 2>&1 || true
  systemctl --user restart sunshine
  echo "display-manager: streaming $target ($([ "$target" = DP-3 ] && echo mirror || echo 'dedicated desktop')), sunshine restarted"
}

cmd_stream_restart() {
  systemctl --user restart sunshine && echo "display-manager: sunshine restarted"
}

cmd_webui() {
  xdg-open https://localhost:47990 >/dev/null 2>&1 &
  echo "display-manager: web UI opening (self-signed cert; the browser will object)"
}

cmd_gui() {
  have qs || die "quickshell (qs) not on PATH; is my.desktop.displayManager wired and switched?"
  # Quickshell's own instance registry, not pgrep: `pgrep -f` matches any shell that
  # merely MENTIONS the command line, including the one running this check.
  if qs -c display-manager list 2>/dev/null | grep -q 'Process ID:'; then
    local id=""
    if have niri; then
      id="$(niri msg --json windows 2>/dev/null |
        jq -r 'first(.[] | select(.app_id == "org.quickshell" and .title == "Display Manager") | .id) // empty' 2>/dev/null || true)"
    fi
    if [ -n "$id" ]; then
      niri msg action focus-window --id "$id" >/dev/null 2>&1 || true
      echo "display-manager: already open (raised)"
    else
      echo "display-manager: already running"
    fi
    return 0
  fi
  exec qs -c display-manager
}
