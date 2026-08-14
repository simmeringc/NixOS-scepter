# wslayout: the data plane for observing and replaying niri workspace layouts.
# Shipped by workspace-layout.nix as a writeShellApplication (which provides the
# shebang, `set -euo pipefail`, and PATH from runtimeInputs), so neither appears here.
#
# Everything the observer knows is computed here, not in QML, for the same reason
# Airlock splits this way: a shell command is testable from a terminal, a QML binding
# is not. Both consumers (the standalone console and the Noctalia bar plugin) read the
# same `wslayout show --json`, so there is exactly one definition of what the layout is.
#
# The model is built from niri's own IPC (`niri msg --json workspaces/windows/outputs`)
# rather than Noctalia's CompositorService, because only niri reports
# layout.pos_in_scrolling_layout, and the column/row grid IS the thing being observed.
#
# Desktop grouping is read from the niri-desktops plugin's settings (../niri-desktops/):
# a lane named "desk:<label>·<n>" belongs to desktop <label>, an unprefixed lane belongs
# to whichever desktop claimed it in foreignMembers, and "desk:<label>" with no lane
# number is that desktop's ANCHOR, bookkeeping rather than a real lane. That file is
# advisory: with the plugin off, every lane reads as loose and everything still works.
#
# Hidden desktops' lanes are parked on the Virtual-1 output (see niri-desktops.nix), so
# any output named Virtual-* is reported parked=true. Nothing here ever moves a window
# TO a parked output; that is the desktops plugin's business, and doing it from a
# restore would strand the window off-screen.

readonly STATE="${XDG_STATE_HOME:-$HOME/.local/state}/wslayout"
readonly PRESETS="$STATE/presets"
readonly DESK_SETTINGS="${XDG_CONFIG_HOME:-$HOME/.config}/noctalia/plugins/sc-niri-desktops/settings.json"

die() {
  printf 'wslayout: %s\n' "$1" >&2
  exit 1
}

need_niri() {
  niri msg --json version >/dev/null 2>&1 || die "niri is not answering IPC (is this a niri session?)"
}

# Preset names become filenames, so keep them to a boring alphabet rather than escaping
# a free-for-all. Rejecting is friendlier than silently mangling: the name is what the
# user types back at `restore`.
slug_ok() {
  case "$1" in
    "" | *[!A-Za-z0-9._-]* | .* ) return 1 ;;
    *) return 0 ;;
  esac
}

preset_path() {
  printf '%s/%s.json' "$PRESETS" "$1"
}

# ---------------------------------------------------------------- the live model

# One jq program, shared by `show` and `capture`, so a preset is by construction the
# same shape the observer displays. Emits:
#   { stamp, outputs[], desktops[{label,display,active,lanes[]}], loose[lanes], stats }
# and each lane carries columns[] (scrolling grid, sorted) plus floats[] (untiled).
# shellcheck disable=SC2016  # this is a jq program; $ws/$wins/$cfg are jq variables
readonly MODEL_JQ='
  def parked: (. // "") | startswith("Virtual-");

  # "desk:2·3" -> "2"; "desk:2" -> "2" (the anchor); anything else -> null.
  def desk_of($n):
    if ($n | type) != "string" then null
    elif ($n | startswith("desk:") | not) then null
    else ($n | ltrimstr("desk:")) as $r
      | if ($r | contains("·")) then ($r | split("·") | .[0]) else $r end
    end;

  def is_anchor($n):
    ($n | type) == "string" and ($n | startswith("desk:")) and (($n | contains("·")) | not);

  def wrec: {
    id: .id,
    app: (.app_id // "?"),
    title: (.title // ""),
    pid: (.pid // null),
    focused: (.is_focused // false),
    floating: (.is_floating // false),
    urgent: (.is_urgent // false),
    col: (.layout.pos_in_scrolling_layout[0]? // null),
    row: (.layout.pos_in_scrolling_layout[1]? // null),
    w: (.layout.window_size[0]? // null),
    h: (.layout.window_size[1]? // null)
  };

  ($cfg.foreignMembers // {}) as $foreign
  | ($cfg.displayNames // {}) as $names
  | ($cfg.laneOrder // {}) as $order
  | ($cfg.activeDesktop // "") as $active

  # Human labels for the outputs. A connector name ("DP-3") is a wiring detail nobody
  # asked to memorise, and niri already knows the monitor is an "LG HDR 4K", so the
  # model carries that and the connector rides along as the secondary fact. Unknown is
  # the literal string niri uses for a display that reported no EDID, not a missing key.
  | ($outs | to_entries | map({
      key: .key,
      value: (if (.key | parked) then "Off-screen"
              elif ((.value.model // "Unknown") != "Unknown") then .value.model
              elif ((.value.make // "Unknown") != "Unknown") then .value.make
              else .key end)
    }) | from_entries) as $outLabels

  | ($ws | map(
      . as $w
      | ($wins | map(select(.workspace_id == $w.id)) | map(wrec)) as $mine
      | (desk_of($w.name) // $foreign[$w.name // ""] // null) as $desk
      | {
          id: $w.id,
          idx: $w.idx,
          name: $w.name,
          # What to CALL this workspace: "<index> - <name>", the same shape the bar
          # pills use (niri-desktops/plugin/Main.qml, displayLabel). The index leads
          # because it is the number you press to get here, and it is the one part
          # that is always true. An unnamed workspace gets the noun as its stand-in,
          # exactly as an unnamed desktop gets "Desktop".
          #
          # The desk:<label>·<k> shape is plumbing owned by the desktops plugin (k is
          # a collision-proof allocation counter, not a position), so it counts as
          # unnamed and must never reach a human.
          display: (($w.idx | tostring) + " - "
                    + (if ($w.name == null) or (desk_of($w.name) != null)
                       then "Workspace" else $w.name end)),
          # The bare name someone typed, "" when they never did. Distinct from `name`
          # above, which is the RAW niri workspace name and is what restore hands to
          # move-window-to-workspace; overwriting that with a display string silently
          # breaks placement, so the two never share a key.
          customName: (if ($w.name == null) or (desk_of($w.name) != null) then "" else $w.name end),
          named: (($w.name != null) and (desk_of($w.name) == null)),
          output: $w.output,
          outputLabel: ($outLabels[$w.output] // $w.output),
          parked: ($w.output | parked),
          active: ($w.is_active // false),
          focused: ($w.is_focused // false),
          urgent: ($w.is_urgent // false),
          anchor: is_anchor($w.name),
          desktop: $desk,
          columns: ([$mine[] | select(.floating | not) | select(.col != null)]
                    | group_by(.col) | sort_by(.[0].col)
                    | map({ index: .[0].col, windows: (. | sort_by(.row // 0)) })),
          floats: [$mine[] | select(.floating)],
          count: ($mine | length)
        }
    )) as $lanes

  # Lane order inside a desktop: the desktops plugin records an explicit order, so
  # honour it and append anything it has not seen yet (a lane created since its last
  # save) in niri idx order rather than dropping it.
  | ([$lanes[] | select(.desktop != null) | .desktop] | unique) as $labels
  | {
      stamp: $stamp,
      host: $host,
      activeDesktop: $active,
      outputs: ($outs | to_entries | map({
        name: .key,
        label: ($outLabels[.key] // .key),
        parked: (.key | parked),
        width: (.value.logical.width // null),
        height: (.value.logical.height // null),
        scale: (.value.logical.scale // null)
      }) | sort_by(.parked, .name)),
      desktops: ($labels | map(. as $l | {
        label: $l,
        # "<index> - <name>", byte for byte what the bar pill shows (displayLabel in
        # niri-desktops/plugin/Main.qml), with "Desktop" standing in until it is
        # renamed. Same string in both places on purpose: the bar and this window are
        # visible at once, and two spellings of one desktop is a puzzle nobody asked
        # to solve.
        display: ($l + " - " + (if (($names[$l] // "") == "") then "Desktop" else $names[$l] end)),
        # The bare name the user typed, "" when they never did. The rename prompt
        # seeds from this, never from `display`, or editing would re-commit the index.
        name: ($names[$l] // ""),
        named: (($names[$l] // "") != ""),
        # 1-based position in the desktop order held by the plugin, which is the argument
        # its renameDesktop IPC expects. Carried here so a caller never has to guess.
        position: (($cfg.dynamicDesktops // []) | index($l) // null | if . == null then null else . + 1 end),
        active: ($l == $active),
        lanes: ([$lanes[] | select(.desktop == $l and (.anchor | not))] as $set
                | (($order[$l] // [])
                   | map(. as $n | ($set | map(select(.name == $n)) | .[0]))
                   | map(select(. != null))) as $known
                | ($known | map(.id)) as $seen
                | $known + ($set | map(select(.id as $i | ($seen | index($i)) == null)) | sort_by(.idx))),
        anchors: [$lanes[] | select(.desktop == $l and .anchor)]
      })),
      # niri keeps one empty workspace at the end of every output at all times. Those
      # are scaffolding, not lanes anyone arranged, so an unnamed empty loose lane is
      # dropped rather than listed as something to look at. A NAMED empty lane stays:
      # someone named it, so it is deliberate and its emptiness is worth seeing.
      loose: ([$lanes[] | select(.desktop == null)
               | select(.named or (.count > 0))] | sort_by(.output, .idx)),
      stats: {
        desktops: ($labels | length),
        lanes: ([$lanes[] | select((.anchor | not) and ((.desktop != null) or .named or (.count > 0)))] | length),
        windows: ($wins | length),
        parked: ([$lanes[] | select(.parked and (.anchor | not) and ((.desktop != null) or .named or (.count > 0)))] | length)
      }
    }
'

live_model() {
  need_niri
  local ws wins outs cfg
  ws=$(niri msg --json workspaces) || die "could not read workspaces"
  wins=$(niri msg --json windows) || die "could not read windows"
  outs=$(niri msg --json outputs) || die "could not read outputs"
  cfg=$(cat "$DESK_SETTINGS" 2>/dev/null) || cfg=""
  [ -n "$cfg" ] || cfg='{}'
  # A corrupt or half-written plugin settings file must not take the observer down
  # with it: fall back to "no desktop grouping" and carry on.
  echo "$cfg" | jq -e . >/dev/null 2>&1 || cfg='{}'

  jq -n \
    --argjson ws "$ws" \
    --argjson wins "$wins" \
    --argjson outs "$outs" \
    --argjson cfg "$cfg" \
    --arg stamp "$(date -Is)" \
    --arg host "$(uname -n)" \
    "$MODEL_JQ"
}

# ---------------------------------------------------------------- human rendering

# The tree `wslayout show` prints without --json. Deliberately plain text: it is the
# thing you paste into a bug report, and it is how this was developed before any QML
# existed.
render_tree() {
  jq -r '
    def wline($w):
      "     " + ($w.app | sub("^.*\\."; ""))
      + (if ($w.title | length) > 0 then "  “" + ($w.title[0:46]) + "”" else "" end)
      + (if $w.w then "  " + ($w.w | tostring) + "×" + ($w.h | tostring) else "" end)
      + (if $w.focused then "  ●" else "" end);

    def lane($l):
      ["  " + (if $l.focused then "▸ " else "  " end)
       + $l.display
       + "  on " + $l.outputLabel + (if $l.parked then " (parked)" else "" end)
       + "  ·  " + ($l.count | tostring) + (if $l.count == 1 then " window" else " windows" end)]
      + [ $l.columns[] | . as $c
          | ("    Column " + ($c.index | tostring)
             + (if ($c.windows | length) > 1 then "  ·  " + ($c.windows | length | tostring) + " stacked" else "" end))
          , ($c.windows[] | wline(.)) ]
      + [ $l.floats[] | "    Floating" , wline(.) ]
      | .[];

    "workspace layout  \(.stamp)",
    "",
    ( .desktops[] | . as $d
      | .display + (if .active then "   ← active" else "" end),
        (.lanes[] | lane(.)),
        "" ),
    ( if (.loose | length) > 0 then
        "unassigned lanes", (.loose[] | lane(.)), ""
      else empty end ),
    "\(.stats.desktops) \(if .stats.desktops == 1 then "desktop" else "desktops" end)"
      + "  ·  \(.stats.lanes) \(if .stats.lanes == 1 then "workspace" else "workspaces" end)"
      + "  ·  \(.stats.windows) \(if .stats.windows == 1 then "window" else "windows" end)"
      + (if .stats.parked > 0 then "  ·  \(.stats.parked) off-screen" else "" end)
  '
}

# ---------------------------------------------------------------- presets

# A preset is the live model plus a launch hint per window, narrowed to one desktop
# unless --all. The hint is resolved at CAPTURE time, while the process is alive and
# /proc still has its cmdline; resolving it at restore would be too late.
#
# argv from /proc wins over the .desktop file, which is the opposite of what a launcher
# would do, and deliberate: `ghostty --gtk-single-instance=false -e btop` restores the
# terminal running btop, while ghostty.desktop restores a bare shell. The whole point of
# a layout preset is getting the SAME windows back, not the same applications. The
# .desktop file is kept as the fallback for windows whose process is gone or unreadable
# (another user's, or one that re-execs into something unrunnable).
#
# argv is stored as an array, not a shell string, so it reaches `niri msg action spawn`
# as distinct arguments and no quoting question is ever asked.
#
# A window does not always OWN its process, and a process serving several windows
# cannot describe any one of them. Two cases, both handled below:
#
#   - X11 windows report the xwayland-satellite pid (niri-xwayland.nix), never their
#     own. Godot and Steam both report the satellite, whose argv is
#     `xwayland-satellite :0 -listenfd ...`, so restoring it would spawn a second X
#     server instead of the app. Its argv is discarded outright.
#   - A single-instance application serves every window from one process, whose argv is
#     whichever invocation happened to start it: right for at most one window, wrong for
#     the rest. Only the program name survives, which reopens the app without pretending
#     to know what was in the window.
#
# Both then fall back to the .desktop entry, which opens the app rather than the wrong
# thing.

# Pids serving more than one window, newline-delimited. Rescanned per capture rather
# than cached for the process lifetime, because `wslayout track` is long-lived and the
# answer changes every time a window opens. Read from the LIVE window list, not the
# narrowed model: a process shared with a window on another desktop is just as unable
# to describe this one.
SHARED_PIDS=""
scan_shared_pids() {
  SHARED_PIDS=$(niri msg --json windows 2>/dev/null | jq -r '
    [.[] | .pid | select(. != null)]
    | group_by(.) | map(select(length > 1) | .[0]) | .[]
  ' 2>/dev/null) || SHARED_PIDS=""
}

# argv[0] with the nix wrapper's leading dot and any path stripped. /proc/<pid>/comm is
# truncated at 15 characters (".xwayland-satel"), which is exactly long enough to be
# unreliable here, so the answer comes from cmdline.
proc_program() {
  local first
  first=$(tr '\0' '\n' < "/proc/$1/cmdline" 2>/dev/null | head -1) || return 0
  first=$(basename "$first" 2>/dev/null)
  printf '%s\n' "${first#.}"
}

# The directory a terminal window was sitting in, or nothing. A terminal's own cwd is
# wherever it was launched from and never moves; the live answer is its child's, because
# ghostty spawns the shell and the shell's cwd tracks every cd. Only ever asked about a
# process this window owns, so the single child IS this window's shell.
#
# Deliberately does NOT capture the foreground program. Re-running an arbitrary command
# at login is not undoable, and a layout tool cannot tell `lazygit` from `ssh prod` or a
# half-finished rebase. A terminal launched with `-e` already carries its command in argv.
terminal_cwd() {
  local pid="$1" kids kid
  [ -d "/proc/$pid" ] || return 0
  kids=$(cat /proc/"$pid"/task/*/children 2>/dev/null | tr ' ' '\n' | grep -v '^$' | sort -u)
  [ -n "$kids" ] || return 0
  # More than one child is a process doing something this cannot reason about, so it
  # declines rather than guesses.
  [ "$(printf '%s\n' "$kids" | wc -l)" -eq 1 ] || return 0
  kid="$kids"
  readlink "/proc/$kid/cwd" 2>/dev/null || true
}

# How to tell an application to start in a directory. Terminals only: a terminal is the
# window whose directory IS its state, and the flag is per-application rather than any
# convention. Add a line here when the terminal changes (dev/shell/ghostty.nix).
cwd_flag() {
  case "$1" in
    com.mitchellh.ghostty) printf -- '--working-directory=%s\n' "$2" ;;
    *) : ;;
  esac
}

launch_hint() {
  local app="$1" pid="$2"
  local argv="null" desktop="null" owned=0

  if [ -n "$pid" ] && [ "$pid" != "null" ] && [ -r "/proc/$pid/cmdline" ]; then
    # NUL-delimited; jq -R/-s with a split is cleaner than fighting bash arrays here.
    # A trailing empty field is normal (cmdline ends in NUL) and gets dropped.
    argv=$(tr '\0' '\n' < "/proc/$pid/cmdline" 2>/dev/null \
      | jq -R . | jq -s 'map(select(. != ""))' 2>/dev/null) || argv="null"
    [ "$(echo "$argv" | jq 'length' 2>/dev/null || echo 0)" -gt 0 ] || argv="null"

    if [ "$argv" != "null" ]; then
      owned=1
      # The satellite is named explicitly as well as caught by the shared-pid test
      # below, because with exactly one X11 window open there is no collision to notice.
      if [ "$(proc_program "$pid")" = "xwayland-satellite" ]; then
        argv="null"
        owned=0
      elif printf '%s\n' "$SHARED_PIDS" | grep -qx -- "$pid"; then
        argv=$(echo "$argv" | jq '.[0:1]')
        owned=0
      fi
    fi
  fi

  # Terminals restore into the directory they were in. Only for a window that owns its
  # process: a shared argv has already been cut back to the program name, and adding a
  # directory to it would attach one window's cwd to all of them.
  if [ "$owned" = 1 ]; then
    local cwd flag
    cwd=$(terminal_cwd "$pid")
    if [ -n "$cwd" ]; then
      flag=$(cwd_flag "$app" "$cwd")
      if [ -n "$flag" ]; then
        # Inserted after argv[0], never appended: ghostty's `-e` swallows everything
        # after it, so a flag on the end becomes an argument to the program instead.
        argv=$(echo "$argv" | jq --arg f "$flag" '
          map(select(startswith("--working-directory") | not))
          | [.[0], $f] + .[1:]')
      fi
    fi
  fi

  # Search the real XDG path rather than a guessed list: on this config most GUI apps
  # come from Home Manager and land in /etc/profiles/per-user, which no hardcoded
  # list would have guessed right.
  local d file=""
  local IFS=:
  for d in ${XDG_DATA_DIRS:-/usr/share} "${XDG_DATA_HOME:-$HOME/.local/share}"; do
    unset IFS
    d="$d/applications"
    [ -d "$d" ] || continue
    if [ -f "$d/$app.desktop" ]; then
      file="$d/$app.desktop"
      break
    fi
    # StartupWMClass is the authoritative app_id <-> desktop link when the basename
    # does not match (Electron apps, mostly).
    local hit
    hit=$(grep -ilx "StartupWMClass=$app" "$d"/*.desktop 2>/dev/null | head -1) || true
    if [ -n "$hit" ]; then
      file="$hit"
      break
    fi
    IFS=:
  done
  unset IFS

  if [ -n "$file" ]; then
    desktop=$(jq -n --arg f "$(basename "$file" .desktop)" '$f')
  fi

  if [ "$argv" = "null" ] && [ "$desktop" = "null" ]; then
    printf 'null\n'
    return
  fi
  jq -n --argjson a "$argv" --argjson d "$desktop" '{argv: $a, desktop: $d}'
}

cmd_capture() {
  local name="" scope="active"
  while [ $# -gt 0 ]; do
    case "$1" in
      --all) scope="all" ;;
      --desktop) shift; scope="desktop:${1:-}" ;;
      -*) die "unknown flag for capture: $1" ;;
      *) if [ -z "$name" ]; then name="$1"; else die "capture takes one name"; fi ;;
    esac
    shift
  done
  [ -n "$name" ] || die "capture needs a name: wslayout capture <name>"
  slug_ok "$name" || die "name must be [A-Za-z0-9._-] and not start with a dot: $name"

  local model
  model=$(live_model) || exit 1

  local label
  case "$scope" in
    all) label="" ;;
    active) label=$(echo "$model" | jq -r '.activeDesktop // ""') ;;
    desktop:*) label="${scope#desktop:}" ;;
  esac

  # Narrow to the chosen desktop. An empty label means "everything", which is also the
  # fallback when the desktops plugin is off and there is nothing to narrow by.
  local narrowed
  narrowed=$(echo "$model" | jq --arg l "$label" '
    if $l == "" then .
    else .desktops = [.desktops[] | select(.label == $l)] | .loose = []
    end
    | if (.desktops | length) == 0 and (.loose | length) == 0
      then error("no lanes matched")
      else . end
  ') || die "nothing to capture (desktop '$label' has no lanes)"

  # Attach launch hints. One pass over every window in the narrowed model.
  scan_shared_pids
  local hints="{}"
  local id app pid
  while IFS=$'\t' read -r id app pid; do
    [ -n "$id" ] || continue
    local h
    h=$(launch_hint "$app" "$pid")
    hints=$(echo "$hints" | jq --arg id "$id" --argjson h "$h" '.[$id] = $h')
  done < <(echo "$narrowed" | jq -r '
    [.desktops[].lanes[], .loose[]]
    | .[] | (.columns[].windows[], .floats[])
    | "\(.id)\t\(.app)\t\(.pid // "")"
  ')

  mkdir -p "$PRESETS"
  echo "$narrowed" | jq \
    --arg name "$name" \
    --arg scope "$label" \
    --argjson hints "$hints" '
      . as $m
      | {
          preset: $name,
          scope: (if $scope == "" then "all" else $scope end),
          saved: $m.stamp,
          host: $m.host,
          outputs: $m.outputs,
          desktops: [$m.desktops[] | {
            label, display,
            lanes: [.lanes[] | {
              name, idx, output, parked,
              columns: [.columns[] | {
                index,
                windows: [.windows[] | . + {launch: ($hints[(.id|tostring)] // null)}]
              }],
              floats: [.floats[] | . + {launch: ($hints[(.id|tostring)] // null)}]
            }]
          }],
          loose: [$m.loose[] | {
            name, idx, output, parked,
            columns: [.columns[] | {
              index,
              windows: [.windows[] | . + {launch: ($hints[(.id|tostring)] // null)}]
            }],
            floats: [.floats[] | . + {launch: ($hints[(.id|tostring)] // null)}]
          }]
        }
    ' > "$(preset_path "$name")" || die "could not write the layout"

  local n
  n=$(jq '[.desktops[].lanes[], .loose[]] | map(.columns[].windows[], .floats[]) | length' "$(preset_path "$name")")
  printf 'saved "%s": %s windows%s\n' "$name" "$n" \
    "$([ -n "$label" ] && printf ' from desktop %s' "$label" || printf ' (all desktops)')"
}

cmd_list() {
  mkdir -p "$PRESETS"
  if [ "${1:-}" = "--json" ]; then
    # Read each file rather than globbing into jq, so one corrupt preset cannot take
    # the whole list down with it.
    local out="[]" f
    for f in "$PRESETS"/*.json; do
      [ -e "$f" ] || continue
      local one
      one=$(jq -c '{
        preset, scope, saved, host,
        windows: ([.desktops[].lanes[], .loose[]] | map(.columns[].windows[], .floats[]) | length),
        lanes: ([.desktops[].lanes[], .loose[]] | length)
      }' "$f" 2>/dev/null) || continue
      out=$(echo "$out" | jq --argjson o "$one" '. + [$o]')
    done
    echo "$out" | jq 'sort_by(.saved) | reverse'
    return
  fi

  # Built into a variable rather than piped straight into `column`: a pipeline runs
  # its left side in a subshell, so a flag set in there never survives to the test.
  local rows="" f line
  for f in "$PRESETS"/*.json; do
    [ -e "$f" ] || continue
    # Same fields, order and wording as the cards in the window: name, when, what it
    # holds, then its scope. One layout described two ways would be one way too many.
    line=$(jq -r '
      ([.desktops[].lanes[], .loose[]]) as $ws
      | ($ws | map(.columns[].windows[], .floats[]) | length) as $n
      | "\(.preset)\t\(.saved[0:16] | sub("T"; " "))\t\($ws | length) \(if ($ws | length) == 1 then "workspace" else "workspaces" end) · \($n) \(if $n == 1 then "window" else "windows" end)\t\(if .scope == "all" then "every desktop" else "desktop " + .scope end)"
    ' "$f" 2>/dev/null) || continue
    rows="$rows$line"$'\n'
  done
  if [ -z "$rows" ]; then
    echo "no layouts saved yet"
  else
    printf '%s' "$rows" | column -t -s$'\t'
  fi
}

cmd_delete() {
  local name="${1:-}"
  [ -n "$name" ] || die "delete needs a name"
  slug_ok "$name" || die "bad name: $name"
  local p
  p=$(preset_path "$name")
  [ -f "$p" ] || die "no such layout: $name"
  rm -f "$p"
  printf 'deleted "%s"\n' "$name"
}

# ---------------------------------------------------------------- restore

# Actions are dispatched as ONE `niri msg action a ; niri msg action b ; ...` chain for
# the reason niri-desktops learned the hard way: niri may process concurrent IPC
# connections out of order, and a focus racing ahead of a move drags focus somewhere
# nobody asked for. Strictly sequential, each applied before the next is sent.
ACTIONS=()

act() {
  local q="" a
  for a in "$@"; do
    q="$q '${a//\'/\'\\\'\'}'"
  done
  ACTIONS+=("niri msg action$q")
}

flush_actions() {
  [ "${#ACTIONS[@]}" -gt 0 ] || return 0
  local script
  script=$(printf '%s ; ' "${ACTIONS[@]}")
  ACTIONS=()
  if [ "$DRY" = 1 ]; then
    printf '%s\n' "${script//' ; '/$'\n'}"
    return 0
  fi
  sh -c "$script" >/dev/null 2>&1
}

# Preset windows are matched to live ones greedily: exact app_id+title first (so two
# terminals each land where they belong), then app_id alone, never reusing a live
# window. Heuristic on purpose. The alternative is refusing to restore anything whose
# title drifted since capture, which for a terminal or a browser is always.
cmd_restore() {
  local name="" spawn=1
  DRY=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --no-spawn) spawn=0 ;;
      --dry-run) DRY=1 ;;
      -*) die "unknown flag for restore: $1" ;;
      *) if [ -z "$name" ]; then name="$1"; else die "restore takes one name"; fi ;;
    esac
    shift
  done
  [ -n "$name" ] || die "restore needs a name: wslayout restore <name>"
  slug_ok "$name" || die "bad name: $name"
  local p
  p=$(preset_path "$name")
  [ -f "$p" ] || die "no such layout: $name (try: wslayout list)"
  need_niri

  # Presets are committed to the repo and therefore travel between machines, but their
  # CONTENTS do not: output names, lane names, and pixel sizes all come from the box
  # that captured them. Warn rather than refuse, because a preset from a machine with
  # the same monitor restores fine and the user is the one who knows.
  local preset_host
  preset_host=$(jq -r '.host // ""' "$p")
  if [ -n "$preset_host" ] && [ "$preset_host" != "$(uname -n)" ]; then
    printf 'note: "%s" was captured on %s, not %s; lanes, outputs and sizes may not match\n' \
      "$name" "$preset_host" "$(uname -n)" >&2
  fi

  # Flatten the preset into placement targets, in the order they must be applied:
  # by lane, then column index, then row. Parked lanes are dropped: a restore must
  # never put a window on the hidden output.
  local targets
  targets=$(jq -c '
    [ (.desktops[].lanes[], .loose[])
      | select(.parked | not)
      | . as $l
      | ( ($l.columns[] | . as $c | ($c.windows | to_entries[]) | {
              lane: $l.name, laneIdx: $l.idx, output: $l.output,
              col: $c.index, row: (.key + 1),
              app: .value.app, title: .value.title,
              w: .value.w, h: .value.h, launch: .value.launch, floating: false
            }),
          ($l.floats[] | {
              lane: $l.name, laneIdx: $l.idx, output: $l.output,
              col: null, row: null,
              app: .app, title: .title, w: .w, h: .h, launch: .launch, floating: true
            }) )
    ] | sort_by(.laneIdx, (.col // 999), (.row // 0))
  ' "$p")

  local total
  total=$(echo "$targets" | jq 'length')
  [ "$total" -gt 0 ] || die "layout \"$name\" has nothing placeable (every workspace off-screen?)"

  # --- spawn missing apps first, then wait, so placement sees them ---------------
  local live
  live=$(niri msg --json windows)

  local missing
  missing=$(jq -n --argjson t "$targets" --argjson w "$live" '
    # Greedy assignment: exact app+title, then app alone. Returns the targets that
    # found no live window.
    #
    # `.used as $used` before the comprehension is load-bearing: inside [$w[] | ...]
    # the input `.` is the WINDOW, so a bare .used reads a field the window does not
    # have, every lookup returns null, and the same window gets handed to every
    # target that wants its app. Bind it out here where `.` is still the accumulator.
    reduce ($t[]) as $x ({used: [], missing: []};
      .used as $used
      | ( [$w[] | select((.app_id // "?") == $x.app)
                | select(.id as $wid | ($used | index($wid)) == null)] ) as $pool
      | ( ([$pool[] | select((.title // "") == $x.title)] | .[0]) // ($pool | .[0]) ) as $hit
      | if $hit == null
        then .missing += [$x]
        else .used += [$hit.id]
        end)
    | .missing
  ')

  local nmissing
  nmissing=$(echo "$missing" | jq 'length')

  if [ "$spawn" = 1 ] && [ "$nmissing" -gt 0 ]; then
    local spawned=0 skipped=0 i
    # Each window's argv is read with its own jq call, one argument per NUL. Fiddlier
    # than a single pass, but an argument containing a space or a newline (a window
    # title, a path) survives verbatim, which no line-oriented split of a joined
    # string does.
    for i in $(seq 0 $((nmissing - 1))); do
      local -a argv=()
      local part
      while IFS= read -r -d '' part; do
        argv+=("$part")
      done < <(echo "$missing" | jq -j --argjson i "$i" '
        .[$i] as $m
        | (if ($m.launch.argv // null) != null then $m.launch.argv
           elif ($m.launch.desktop // null) != null then ["gtk-launch", $m.launch.desktop]
           else [] end)
        | .[] | (., "\u0000")')
      if [ "${#argv[@]}" -gt 0 ]; then
        act spawn -- "${argv[@]}"
        spawned=$((spawned + 1))
      else
        skipped=$((skipped + 1))
      fi
    done

    if [ "$spawned" -gt 0 ]; then
      printf 'spawning %s missing window(s)\n' "$spawned"
      flush_actions
      # Wait for the window count to stop climbing rather than for a fixed sleep:
      # apps start at wildly different speeds and a fixed wait is either a stall or
      # a race. Give up after ~8s and place whatever arrived.
      if [ "$DRY" = 0 ]; then
        local before now stable=0 i
        before=$(niri msg --json windows | jq 'length')
        for i in $(seq 1 40); do
          sleep 0.2
          now=$(niri msg --json windows | jq 'length')
          if [ "$now" = "$before" ]; then
            stable=$((stable + 1))
            if [ "$stable" -ge 4 ]; then break; fi
          else
            stable=0
            before="$now"
          fi
        done
      fi
      live=$(niri msg --json windows)
    fi
    if [ "$skipped" -gt 0 ]; then
      printf 'skipped %s window(s) with no known launch command\n' "$skipped"
    fi
  fi

  # --- assign live windows to targets ------------------------------------------
  local plan
  plan=$(jq -n --argjson t "$targets" --argjson w "$live" '
    reduce ($t[]) as $x ({used: [], plan: []};
      .used as $used
      | ( [$w[] | select((.app_id // "?") == $x.app)
                | select(.id as $wid | ($used | index($wid)) == null)] ) as $pool
      | ( ([$pool[] | select((.title // "") == $x.title)] | .[0]) // ($pool | .[0]) ) as $hit
      | if $hit == null then .
        else .used += [$hit.id] | .plan += [$x + {id: $hit.id}]
        end)
    | .plan
  ')

  local placed
  placed=$(echo "$plan" | jq 'length')
  [ "$placed" -gt 0 ] || die "no live windows matched layout \"$name\""

  # --- ensure target lanes exist ------------------------------------------------
  # A named lane that no longer exists is recreated by naming the trailing empty
  # workspace on its output. niri always keeps one empty workspace at the end of every
  # output, so there is always something to name; set-workspace-name acts on the
  # focused workspace, hence the focus/name pair.
  local existing focus_before ws_before
  existing=$(niri msg --json workspaces)
  ws_before=$(echo "$existing" | jq -r '[.[] | select(.is_focused)] | .[0].name // (.[0].idx | tostring) // ""')
  focus_before=$(echo "$live" | jq -r '[.[] | select(.is_focused)] | .[0].id // ""')

  local lane out
  while IFS=$'\t' read -r lane out; do
    [ -n "$lane" ] && [ "$lane" != "null" ] || continue
    if ! echo "$existing" | jq -e --arg n "$lane" 'any(.[]; .name == $n)' >/dev/null; then
      # Pick the trailing (empty) workspace on the right output and name it.
      local target_idx
      target_idx=$(echo "$existing" | jq -r --arg o "$out" '[.[] | select(.output == $o)] | max_by(.idx) | .idx // empty')
      if [ -n "$target_idx" ]; then
        act focus-monitor "$out"
        act focus-workspace "$target_idx"
        act set-workspace-name "$lane"
        printf 'recreating lane %s on %s\n' "$lane" "$out"
      fi
    fi
  done < <(echo "$plan" | jq -r '[.[] | {lane, output}] | unique | .[] | "\(.lane // "")\t\(.output)"')
  flush_actions

  # --- move every window to its lane, without dragging focus along ---------------
  local id ref
  while IFS=$'\t' read -r id ref; do
    [ -n "$id" ] || continue
    act move-window-to-workspace --window-id "$id" --focus false "$ref"
  done < <(echo "$plan" | jq -r '.[] | "\(.id)\t\(.lane // (.laneIdx | tostring))"')
  flush_actions

  # --- flatten every target lane to one window per column ------------------------
  # The build step below assumes each planned window starts as its own column. That
  # holds for a window that was just moved in, but NOT for one that was already on its
  # target lane stacked with another: moving a window to the workspace it is already on
  # is not guaranteed to extract it from its column. Rather than rely on that, flatten
  # explicitly first. expel-window-from-column peels the BOTTOM window of the focused
  # column into a column of its own, so n-1 expels reduce any stack to singles.
  #
  # Re-queried rather than reusing $live: the move phase above has already changed
  # which windows sit where, and flattening against the pre-move picture would miss
  # stacks the move itself created.
  local after_move
  if [ "$DRY" = 1 ]; then
    after_move="$live"
  else
    after_move=$(niri msg --json windows)
  fi

  local lane_ids
  lane_ids=$(echo "$plan" | jq -c '[.[] | .id] | unique')
  local topid extra
  while IFS=$'\t' read -r topid extra; do
    [ -n "$topid" ] || continue
    for _ in $(seq 1 "$extra"); do
      act focus-window --id "$topid"
      act expel-window-from-column
    done
  done < <(jq -rn --argjson w "$after_move" --argjson ids "$lane_ids" '
    # Columns (per workspace) that hold more than one window and contain at least one
    # window this restore is about. Everything else is left alone: a restore should not
    # rearrange windows the preset never mentioned.
    [$w[] | select(.layout.pos_in_scrolling_layout != null)]
    | group_by([.workspace_id, .layout.pos_in_scrolling_layout[0]])
    | map(select(length > 1))
    | map(select(any(.[]; .id as $wid | ($ids | index($wid)) != null)))
    | .[]
    | (sort_by(.layout.pos_in_scrolling_layout[1]) | .[0].id) as $top
    | "\($top)\t\(length - 1)"
  ')
  flush_actions

  # --- order the columns and rebuild multi-row columns ---------------------------
  # move-column-to-index and consume-window-into-column both act on the FOCUSED
  # column, so this is necessarily a focus-then-act loop. Columns are walked in
  # ascending target order, so each one lands in a region already settled to its left.
  #
  # Per column: seat the top window at the target index FIRST, then bring each
  # remaining window to the slot immediately right of it and fold it in. Seating
  # first matters. Consuming before the column is placed leaves the merged column
  # wherever it happened to be, and the later move has to guess an index in a
  # layout whose column count has been shrinking underneath it.
  local lanes
  lanes=$(echo "$plan" | jq -c '[.[] | .lane] | unique | map(select(. != null))')
  local ln
  while read -r ln; do
    [ -n "$ln" ] || continue
    local col
    while read -r col; do
      [ -n "$col" ] || continue
      local ids
      ids=$(echo "$plan" | jq -r --arg l "$ln" --argjson c "$col" \
        '[.[] | select(.lane == $l and .col == $c)] | sort_by(.row) | .[].id')
      local first="" wid
      while read -r wid; do
        [ -n "$wid" ] || continue
        if [ -z "$first" ]; then
          first="$wid"
          act focus-window --id "$first"
          act move-column-to-index "$col"
        else
          act focus-window --id "$wid"
          act move-column-to-index "$((col + 1))"
          act focus-window --id "$first"
          act consume-window-into-column
        fi
      done <<< "$ids"
    done < <(echo "$plan" | jq -r --arg l "$ln" '[.[] | select(.lane == $l and .col != null) | .col] | unique | sort | .[]')
  done < <(echo "$lanes" | jq -r '.[]')
  flush_actions

  # --- sizes ---------------------------------------------------------------------
  # Widths are per column, heights per window. Both are best-effort: a window with a
  # size hint niri cannot satisfy just keeps the size it has.
  local wid w h
  while IFS=$'\t' read -r wid w h; do
    [ -n "$wid" ] || continue
    if [ "$w" != "null" ] && [ -n "$w" ]; then
      act set-window-width --id "$wid" "$w"
    fi
    if [ "$h" != "null" ] && [ -n "$h" ]; then
      act set-window-height --id "$wid" "$h"
    fi
  done < <(echo "$plan" | jq -r '.[] | "\(.id)\t\(.w // "null")\t\(.h // "null")"')
  flush_actions

  # --- put focus back where it started -------------------------------------------
  if [ -n "$focus_before" ] && [ "$focus_before" != "null" ]; then
    act focus-window --id "$focus_before"
  elif [ -n "$ws_before" ]; then
    act focus-workspace "$ws_before"
  fi
  flush_actions

  local unmatched=$((total - placed))
  printf 'restored "%s": placed %s of %s window(s)%s\n' "$name" "$placed" "$total" \
    "$([ "$unmatched" -gt 0 ] && printf ', %s unmatched' "$unmatched" || true)"
}

# ---------------------------------------------------------------- gui

# Idempotent, same contract as `airlock gui`: raise the console if one is already
# running rather than starting a second.
#
# Quickshell's own instance registry answers "is it open", NOT pgrep. A `pgrep -f` for
# the command line also matches any shell that merely MENTIONS it, including the one
# running the check, so the console would look permanently open and never start. (Not
# theoretical: the same pattern killed this script's own shell during development.)
cmd_gui() {
  command -v qs >/dev/null 2>&1 || die "quickshell (qs) not on PATH; is this feature switched in?"
  if qs -c wslayout-console list 2>/dev/null | grep -q 'Process ID:'; then
    local id=""
    if command -v niri >/dev/null 2>&1; then
      id=$(niri msg --json windows 2>/dev/null \
        | jq -r 'first(.[] | select(.app_id == "org.quickshell" and .title == "Workspace Layout") | .id) // empty' 2>/dev/null || true)
    fi
    if [ -n "$id" ]; then
      niri msg action focus-window --id "$id" >/dev/null 2>&1 || true
      echo "wslayout: console already open (raised)"
    else
      echo "wslayout: console already running"
    fi
    return 0
  fi
  exec qs -c wslayout-console
}

# ---------------------------------------------------------------- entry

usage() {
  cat <<'EOF'
wslayout - observe and replay niri workspace layouts

  wslayout show [--json]              print the live layout (tree, or the raw model)
  wslayout capture <name> [--all]     save the active desktop's layout (--all: every desktop)
                       [--desktop L]  save desktop L instead
  wslayout list [--json]              list saved layouts
  wslayout restore <name> [--dry-run] put a saved layout back
                          [--no-spawn]  place only what is already open
  wslayout delete <name>              remove a saved layout
  wslayout gui                        open the observer window (raises an existing one)

Saved layouts live in the nixos repo, at
modules/features/desktop/niri/workspace-layout/presets/, reached through a symlink at
~/.local/state/wslayout/presets. They are version controlled: commit after saving one.
EOF
}

DRY=0
case "${1:-show}" in
  show)
    shift || true
    if [ "${1:-}" = "--json" ]; then
      live_model
    else
      live_model | render_tree
    fi
    ;;
  capture) shift; cmd_capture "$@" ;;
  list)    shift; cmd_list "$@" ;;
  restore) shift; cmd_restore "$@" ;;
  delete)  shift; cmd_delete "$@" ;;
  gui)     shift; cmd_gui "$@" ;;
  -h | --help | help) usage ;;
  *) die "unknown command: $1 (try --help)" ;;
esac
