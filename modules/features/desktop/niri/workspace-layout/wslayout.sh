# wslayout: the data plane for observing and replaying niri workspace layouts, for
# carrying the session across a reboot, and for reopening the window just closed.
# Shipped by workspace-layout.nix as a writeShellApplication (which provides the
# shebang, `set -euo pipefail`, and PATH from runtimeInputs), so neither appears here.
#
# Everything the observer knows is computed here, not in QML, for the same reason
# Security Manager splits this way: a shell command is testable from a terminal, a QML binding
# is not. Every consumer (System Settings' Workspaces section, the rollup) reads the
# same `wslayout show --json`, so there is exactly one definition of what the layout is.
#
# The model is built from niri's own IPC (`niri msg --json workspaces/windows/outputs`)
# rather than Noctalia's CompositorService, because only niri reports
# layout.pos_in_scrolling_layout, and the column/row grid IS the thing being observed.
#
# Workspace grouping is read from the niri-desktops plugin's settings (../niri-desktops/):
# a lane named "desk:<label>·<n>" belongs to workspace <label>, an unprefixed lane belongs
# to whichever workspace claimed it in foreignMembers, and "desk:<label>" with no lane
# number is that workspace's ANCHOR, bookkeeping rather than a real lane. That file is
# advisory: with the plugin off, every lane reads as loose and everything still works.
#
# Hidden workspaces' lanes are parked on the DP-1 parking output (niri-desktops.nix; the
# name must match my.desktop.niri.parkingOutput), reported parked=true. Nothing here
# ever moves a window TO a parked output; that is the workspaces plugin's business, and
# doing it from a restore would strand the window off-screen.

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

# "session" is reserved. It resolves outside the presets directory because that
# directory is a symlink into the repo working tree, and the session snapshot is
# rewritten by a timer: kept there it would leave the repo permanently dirty. See the
# session section below and workspace-layout.nix.
preset_path() {
  if [ "$1" = "session" ]; then
    printf '%s/session.json' "$STATE"
  else
    printf '%s/%s.json' "$PRESETS" "$1"
  fi
}

# ---------------------------------------------------------------- the live model

# One jq program, shared by `show` and `capture`, so a preset is by construction the
# same shape the observer displays. Emits:
#   { stamp, outputs[], workspaces[{label,display,active,lanes[]}], loose[lanes], stats }
# and each lane carries columns[] (scrolling grid, sorted) plus floats[] (untiled).
# shellcheck disable=SC2016  # this is a jq program; $ws/$wins/$cfg are jq variables
readonly MODEL_JQ='
  def parked: (. // "") == "DP-1";

  # The desk-name codec, mirroring the plugin (parseDesk in Main.qml): desk:2 and
  # desk:2·3 are the primary set, desk:2@DP-2·3 another display, and
  # desk:2@DP-2~1·3 a lane RETIRED to recovery generation 1.
  def desk_parse($n):
    if ($n | type) != "string" then null
    elif ($n | startswith("desk:") | not) then null
    else ($n | ltrimstr("desk:")) as $r
      | (if ($r | contains("·")) then ($r | split("·") | .[0]) else $r end) as $head
      | (if ($head | contains("@")) then ($head | split("@")) else [$head, ""] end) as $hp
      | ($hp[1] // "") as $kp
      | { label: $hp[0],
          key: (if ($kp | contains("~")) then ($kp | split("~") | .[0]) else $kp end),
          gen: (if ($kp | contains("~")) then ($kp | split("~") | .[1]) else null end) }
    end;

  # The QUALIFIED label of a live desk name: "2" for primary, "2@DP-2" for another
  # display. Retired names answer null (the recovery section carries them).
  def desk_of($n):
    desk_parse($n) as $d
    | if $d == null or $d.gen != null then null
      elif $d.key == "" then $d.label
      else ($d.label + "@" + $d.key) end;

  def is_desk($n): desk_parse($n) != null;

  def is_retired($n): desk_parse($n) as $d | $d != null and $d.gen != null;

  def is_anchor($n):
    ($n | type) == "string" and ($n | startswith("desk:")) and (($n | contains("·")) | not);

  # One workspace record, parameterized over its set: $l the bare label, $q the
  # qualified one its lanes carry in .desktop, then that set: display names, lane
  # order, dynamicDesktops, active label. Lane order honours the recorded order and
  # appends anything it has not seen yet in niri idx order rather than dropping it.
  def deskrec($lanes; $l; $q; $nm; $ord; $dyn; $act):
    { label: $l,
      display: ($l + " - " + (if (($nm[$l] // "") == "") then "Workspace" else $nm[$l] end)),
      name: ($nm[$l] // ""),
      named: (($nm[$l] // "") != ""),
      # Position is the index in LABEL order, never the raw array order: the plugin
      # resolves a position against label-sorted pills, and the recorded array is
      # not promised sorted (a rotation once left [1,3,2] behind, and every
      # position-addressed verb then hit the neighbour).
      position: (($dyn // []) | sort_by(tonumber? // 0) | index($l) // null | if . == null then null else . + 1 end),
      active: ($l == $act),
      lanes: ([$lanes[] | select(.desktop == $q and (.anchor | not))] as $set
              | (($ord[$l] // [])
                 | map(. as $n2 | ($set | map(select(.name == $n2)) | .[0]))
                 | map(select(. != null))) as $known
              | ($known | map(.id)) as $seen
              | $known + ($set | map(select(.id as $i | ($seen | index($i)) == null)) | sort_by(.idx))),
      anchors: [$lanes[] | select(.desktop == $q and .anchor)] };

  # Sizes are recorded twice, in pixels and as a share of the output they were measured
  # on. Pixels are exact and are what a restore onto the same monitor uses. The share is
  # for the case pixels cannot survive: niri stores a pixel width as a FIXED column
  # width, so a lane parked on the 682-wide virtual output (niri-desktops.nix) would
  # come back squeezed and STAY squeezed after the workspace unparks. A proportion moves
  # with the lane. It is approximate, because a niri percentage is a share of the usable
  # strip and that is the logical width less gaps this cannot see, so it is used only
  # when the exact answer is unavailable.
  #
  # (No apostrophes below this line: the whole program is one single-quoted shell
  # string, and one apostrophe ends it.)
  def wrec($ow; $oh): {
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
    h: (.layout.window_size[1]? // null),
    # (w + gaps) / (output - gaps), not the naive w/output: a niri percentage is a share
    # of the usable strip, and the strip is the logical size less one gap at each end
    # and one between every pair of columns. Checked both ways on both outputs, where a
    # half-width column reads 317 of 682 and 1256 of 2560 and this returns 50.0 for
    # both, which the naive form does not. GAPS is niri default 16; config.kdl overrides
    # only the focus ring, so if a gaps line is ever added there, change it here too.
    wpct: (if ($ow // 0) > 16 and (.layout.window_size[0]? // null) != null
           then ([(((.layout.window_size[0] + 16) / ($ow - 16)) * 1000 | round) / 10, 100] | min)
           else null end),
    hpct: (if ($oh // 0) > 16 and (.layout.window_size[1]? // null) != null
           then ([(((.layout.window_size[1] + 16) / ($oh - 16)) * 1000 | round) / 10, 100] | min)
           else null end)
  };

  ($cfg.displays // {}) as $displaysCfg
  | ($cfg.recovery // {}) as $recoveryCfg
  # Foreign membership across every set, values as QUALIFIED labels: the primary
  # map keeps bare labels, each displays.<key> map contributes label@key. A lane
  # name is claimed at most once, so the merge cannot collide.
  | (($cfg.foreignMembers // {})
     + ([$displaysCfg | to_entries[] | .key as $dk
         | ((.value.foreignMembers // {}) | to_entries[])
         | {key: .key, value: (.value + "@" + $dk)}]
        | from_entries)) as $foreign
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
      | ($outs[$w.output].logical.width // null) as $ow
      | ($outs[$w.output].logical.height // null) as $oh
      | ($wins | map(select(.workspace_id == $w.id)) | map(wrec($ow; $oh))) as $mine
      | (desk_of($w.name) // $foreign[$w.name // ""] // null) as $desk
      | {
          id: $w.id,
          idx: $w.idx,
          name: $w.name,
          # What to CALL this lane: "<index> - <name>", the same shape the bar
          # pills use (niri-desktops/plugin/Main.qml, displayLabel). The index leads
          # because it is the number you press to get here, and it is the one part
          # that is always true. An unnamed lane gets the noun as its stand-in,
          # exactly as an unnamed workspace gets "Workspace".
          #
          # The desk:<label>·<k> shape is plumbing owned by the workspaces plugin (k is
          # a collision-proof allocation counter, not a position), so it counts as
          # unnamed and must never reach a human.
          display: (($w.idx | tostring) + " - "
                    + (if ($w.name == null) or is_desk($w.name)
                       then "Lane" else $w.name end)),
          # The bare name someone typed, "" when they never did. Distinct from `name`
          # above, which is the RAW niri lane name and is what restore hands to
          # move-window-to-workspace; overwriting that with a display string silently
          # breaks placement, so the two never share a key.
          customName: (if ($w.name == null) or is_desk($w.name) then "" else $w.name end),
          named: (($w.name != null) and (is_desk($w.name) | not)),
          retired: is_retired($w.name),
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

  # Lane order inside a workspace: the workspaces plugin records an explicit order, so
  # honour it and append anything it has not seen yet (a lane created since its last
  # save) in niri idx order rather than dropping it. The top-level desktops array
  # keeps its old shape and means THE PRIMARY SET, so every existing consumer is
  # unchanged; the sets array carries every display, primary included.
  | ([$lanes[] | select(.desktop != null) | .desktop] | unique) as $labels
  # Numeric order, not the string order `unique` leaves: "10" sorts before "2"
  # there, and the list order must agree with the positions deskrec assigns.
  | ($labels | map(select(contains("@") | not)) | sort_by(tonumber? // 0)) as $primaryLabels
  | ($primaryLabels | map(. as $l
      | deskrec($lanes; $l; $l; $names; $order; ($cfg.dynamicDesktops // []); $active))) as $primaryDesks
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
      desktops: $primaryDesks,
      # Every display carrying its own workspace set, primary first. `set` keys are
      # connector names; the primary output mirrors the plugin pin (Main.qml
      # sessionOutput, config.kdl 0,0) the same way `parked` mirrors DP-1.
      # `online` comes from the plugin desktopRows probe, best effort: a set the
      # plugin does not hold online (unplugged, or the stream plug parked away) is
      # false, and with no probe at all (shell down) every set reads true so the
      # GUIs degrade to the pre-flag behavior instead of graying everything.
      sets: ((($rows.rows // []) | map(select(.online == true) | .key)) as $onlineKeys
             | (($rows.rows // []) | length > 0) as $probed
             | [{ key: "",
                output: "DP-3",
                device: ($outLabels["DP-3"] // "DP-3"),
                activeDesktop: $active,
                online: (($probed | not) or (($onlineKeys | index("")) != null)),
                desktops: $primaryDesks }]
             + [$displaysCfg | to_entries[] | .key as $dk | .value as $dv
                | { key: $dk,
                    output: $dk,
                    device: ($dv.device // ($outLabels[$dk] // $dk)),
                    activeDesktop: (($dv.activeDesktop // "") | tostring),
                    online: (($probed | not) or (($onlineKeys | index($dk)) != null)),
                    desktops: ((($dv.dynamicDesktops // []) | map(tostring) | sort_by(tonumber? // 0))
                               | map(. as $l | deskrec($lanes; $l; ($l + "@" + $dk);
                                       ($dv.displayNames // {});
                                       ($dv.laneOrder // {});
                                       (($dv.dynamicDesktops // []) | map(tostring));
                                       (($dv.activeDesktop // "") | tostring)))) }]),
      # Retired sets waiting in the recovery area, workspaces BY NAME with their
      # surviving lanes and window counts.
      recovery: ([$recoveryCfg | to_entries[] | .key as $rk | .value as $rv
                  | ($rk | split("~")) as $rp
                  | { recKey: $rk,
                      fromKey: ($rp[0] // $rk),
                      device: ($rv.device // ($rp[0] // $rk)),
                      at: ($rv.at // ""),
                      workspaces: ((($rv.dynamicDesktops // []) | map(tostring))
                        | map(. as $l
                          | ([$lanes[]
                              | select(.retired)
                              | select((desk_parse(.name)) as $d
                                  | $d != null and $d.key == ($rp[0] // $rk)
                                    and $d.gen == ($rp[1] // null) and $d.label == $l)]
                             + [$lanes[] | select(.name != null)
                                | select(((($rv.foreignMembers // {})[.name // ""]) // null) == $l)]) as $rlanes
                          | { label: $l,
                              name: ((($rv.displayNames // {})[$l]) // ("Workspace " + $l)),
                              laneCount: ($rlanes | length),
                              winCount: ([$rlanes[].count] | add // 0) })) }]),
      # Which set holds the keyboard, best effort from outside the plugin: the
      # focused lane on a recorded display is that set, everything else is primary.
      focusedSet: (($ws | map(select(.is_focused)) | .[0].output // null) as $fout
                   | if $fout == null or ($fout | parked) then ""
                     elif ($displaysCfg | has($fout)) then $fout
                     else "" end),
      # niri keeps one empty lane at the end of every output at all times. Those
      # are scaffolding, not lanes anyone arranged, so an unnamed empty loose lane is
      # dropped rather than listed as something to look at. A NAMED empty lane stays:
      # someone named it, so it is deliberate and its emptiness is worth seeing.
      # Retired recovery lanes are the recovery section above, never loose.
      loose: ([$lanes[] | select(.desktop == null)
               | select(.retired | not)
               | select(.named or (.count > 0))] | sort_by(.output, .idx)),
      stats: {
        desktops: ($primaryLabels | length),
        lanes: ([$lanes[] | select((.anchor | not) and (.retired | not) and ((.desktop != null) or .named or (.count > 0)))] | length),
        windows: ($wins | length),
        parked: ([$lanes[] | select(.parked and (.anchor | not) and (.retired | not) and ((.desktop != null) or .named or (.count > 0)))] | length),
        sets: (1 + ($displaysCfg | length)),
        recovery: ($recoveryCfg | length)
      }
    }
'

live_model() {
  need_niri
  local ws wins outs cfg
  # The three reads run in parallel: the window refreshes on every event burst, and
  # serial reads made the whole model cost ~240ms per refresh; parallel is roughly
  # half that. Files rather than command substitution so `wait` can report failure.
  local d
  d=$(mktemp -d)
  niri msg --json workspaces > "$d/ws" &
  niri msg --json windows > "$d/wins" &
  niri msg --json outputs > "$d/outs" &
  # Best effort, never fatal: which sets the plugin holds ONLINE, for the model
  # sets[].online flag. The model must keep working with the shell down, so a
  # missing or garbled answer degrades to "assume online" inside the jq.
  { noctalia-shell ipc call plugin:sc-niri-desktops desktopRows > "$d/rows" 2>/dev/null || true; } &
  wait || { rm -rf "$d"; die "could not read the niri model"; }
  ws=$(cat "$d/ws")
  wins=$(cat "$d/wins")
  outs=$(cat "$d/outs")
  local rows
  rows=$(cat "$d/rows" 2>/dev/null) || rows=""
  rm -rf "$d"
  [ -n "$ws" ] && [ -n "$wins" ] && [ -n "$outs" ] || die "could not read the niri model"
  echo "$rows" | jq -e . >/dev/null 2>&1 || rows='{}'
  cfg=$(cat "$DESK_SETTINGS" 2>/dev/null) || cfg=""
  [ -n "$cfg" ] || cfg='{}'
  # A corrupt or half-written plugin settings file must not take the observer down
  # with it: fall back to "no workspace grouping" and carry on.
  echo "$cfg" | jq -e . >/dev/null 2>&1 || cfg='{}'

  jq -n \
    --argjson ws "$ws" \
    --argjson wins "$wins" \
    --argjson outs "$outs" \
    --argjson cfg "$cfg" \
    --argjson rows "$rows" \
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
    ( (.sets // [{key: "", desktops: .desktops}]) as $sets
      | $sets[] | . as $s
      | ( if ($sets | length) > 1 then (($s.device // $s.output // "primary") + ":"), "" else empty end ),
        ( $s.desktops[] | . as $d
          | .display + (if .active then "   ← active" else "" end),
            (.lanes[] | lane(.)),
            "" ) ),
    ( if ((.recovery // []) | length) > 0 then
        ( .recovery[] | . as $r
          | ("in recovery from " + $r.device + ":"),
            ( $r.workspaces[]
              | "    " + .label + " - " + (if .name == ("Workspace " + .label) then "Workspace" else .name end)
                + "  ·  " + (.winCount | tostring) + (if .winCount == 1 then " window" else " windows" end) ),
            "" )
      else empty end ),
    ( if (.loose | length) > 0 then
        "unassigned lanes", (.loose[] | lane(.)), ""
      else empty end ),
    "\(.stats.desktops) \(if .stats.desktops == 1 then "workspace" else "workspaces" end)"
      + "  ·  \(.stats.lanes) \(if .stats.lanes == 1 then "lane" else "lanes" end)"
      + "  ·  \(.stats.windows) \(if .stats.windows == 1 then "window" else "windows" end)"
      + (if .stats.parked > 0 then "  ·  \(.stats.parked) off-screen" else "" end)
      + (if (.stats.sets // 1) > 1 then "  ·  \(.stats.sets) displays" else "" end)
      + (if (.stats.recovery // 0) > 0 then "  ·  \(.stats.recovery) in recovery" else "" end)
  '
}

# ---------------------------------------------------------------- presets

# A preset is the live model plus a launch hint per window, narrowed to one workspace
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
# narrowed model: a process shared with a window on another workspace is just as unable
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

# A command that still exists, given the one a preset recorded. Most .desktop entries
# here name an absolute store path, and a store path is not forever: the weekly GC
# (base/nix.nix) collects it once the package is upgraded, and a preset from before that
# upgrade then names a file that is gone. Falling back to the program name lets PATH
# answer with the current version instead of the spawn failing with nothing to show.
runnable() {
  case "$1" in
    /*) if [ -e "$1" ]; then printf '%s\n' "$1"; else basename "$1"; fi ;;
    *) printf '%s\n' "$1" ;;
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
    # StartupWMClass is the authoritative app_id <-> workspace link when the basename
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

  local dexec="null"
  if [ -n "$file" ]; then
    desktop=$(jq -n --arg f "$(basename "$file" .desktop)" '$f')

    # The command out of the entry, split on whitespace with the field codes (%f, %U and
    # friends, placeholders for files a restore does not have) dropped.
    #
    # Read here rather than handed to `gtk-launch <name>` at restore: gtk-launch is
    # not installed, and a
    # spawn that fails leaves no error anywhere. Since the fallback is the only path
    # for every X11 window (whose pid belongs to xwayland-satellite, see above), a
    # silent failure there would mean no X11 application ever came back.
    #
    # Quoted arguments containing spaces are not handled. No entry on this machine has
    # one, and the alternative is running eval over a file this is about to execute.
    local execline
    execline=$(grep -m1 '^Exec=' "$file" 2>/dev/null | cut -d= -f2-) || true
    if [ -n "$execline" ]; then
      local -a etok=() ekeep=()
      local e
      read -ra etok <<< "$execline"
      for e in "${etok[@]}"; do
        case "$e" in
          %[a-zA-Z]) continue ;;
        esac
        ekeep+=("$e")
      done
      if [ "${#ekeep[@]}" -gt 0 ]; then
        dexec=$(printf '%s\n' "${ekeep[@]}" | jq -R . | jq -sc .)
      fi
    fi
  fi

  if [ "$argv" = "null" ] && [ "$desktop" = "null" ]; then
    printf 'null\n'
    return
  fi
  jq -n --argjson a "$argv" --argjson d "$desktop" --argjson e "$dexec" \
    '{argv: $a, desktop: $d, exec: $e}'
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

  # Narrow to the chosen workspace. An empty label means "everything", which is also the
  # fallback when the workspaces plugin is off and there is nothing to narrow by.
  local narrowed
  narrowed=$(echo "$model" | jq --arg l "$label" '
    if $l == "" then .
    else .desktops = [.desktops[] | select(.label == $l)] | .loose = []
    end
    | if (.desktops | length) == 0 and (.loose | length) == 0
      then error("no lanes matched")
      else . end
  ') || die "nothing to capture (workspace '$label' has no lanes)"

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
    "$([ -n "$label" ] && printf ' from workspace %s' "$label" || printf ' (all workspaces)')"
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
        lanes: ([.desktops[].lanes[], .loose[]] | length),
        # The layout at a glance for the window'\''s mini-map: column counts per
        # lane per workspace, nothing more — enough to recognize a shape without
        # shipping every window record twice.
        shape: {
          desktops: [.desktops[] | {label, lanes: [.lanes[] | (.columns | length)]}],
          loose: [.loose[] | (.columns | length)]
        }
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
  local name="" spawn=1 plan=0
  DRY=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --no-spawn) spawn=0 ;;
      --dry-run) DRY=1 ;;
      --plan) plan=1 ;;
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
  # by lane, then column index, then row.
  #
  # A parked lane is kept when it belongs to a workspace and dropped when it does not.
  # The distinction is who owns the parking: a desk:<label>·<k> lane sits on the virtual
  # output because its workspace is hidden, and the workspaces plugin brings it back the
  # moment that workspace is switched to, so placing a window there is placing it where it
  # lives. A LOOSE lane on the parking output has nobody to bring it back, and a window sent there
  # is stranded off-screen with no way to reach it.
  local targets
  targets=$(jq -c '
    [ ( (.desktops[].lanes[] | . + {managed: true}), (.loose[] | . + {managed: false}) )
      | select((.parked | not) or .managed)
      | . as $l
      | ( ($l.columns[] | . as $c | ($c.windows | to_entries[]) | {
              lane: $l.name, laneIdx: $l.idx, output: $l.output, parked: $l.parked,
              col: $c.index, row: (.key + 1),
              app: .value.app, title: .value.title,
              w: .value.w, h: .value.h,
              wpct: .value.wpct, hpct: .value.hpct,
              launch: .value.launch, floating: false
            }),
          ($l.floats[] | {
              lane: $l.name, laneIdx: $l.idx, output: $l.output, parked: $l.parked,
              col: null, row: null,
              app: .app, title: .title, w: .w, h: .h,
              wpct: .wpct, hpct: .hpct,
              launch: .launch, floating: true
            }) )
    ] | sort_by(.laneIdx, (.col // 999), (.row // 0))
      # A stable identity per target, so a window spawned FOR one can be pinned to it.
      # Nothing else in the preset distinguishes two windows of the same application.
      | to_entries | map(.value + {tix: .key})
  ' "$p")

  local total
  total=$(echo "$targets" | jq 'length')
  [ "$total" -gt 0 ] || die "layout \"$name\" has nothing placeable (every lane off-screen?)"

  # --- spawn missing apps first, then wait, so placement sees them ---------------
  local live
  live=$(niri msg --json windows)

  # Which live windows a restore is ALLOWED to touch, and it is not all of them.
  #
  # Matching on app_id alone meant a preset whose own windows were gone would reach out
  # and drag in any window of the same application from anywhere else on the machine:
  # restoring a three-terminal layout emptied three unrelated lanes of their terminals.
  # A window qualifies only if it was spawned by this restore, or is already on a lane
  # the preset owns, or still carries the exact title the preset recorded. The last
  # clause is what lets a window that wandered off be gathered back, while a window that
  # merely shares an application is left where it is.
  local pre_ids on_lane
  pre_ids=$(echo "$live" | jq -c '[.[].id]')
  on_lane=$(jq -cn \
    --argjson w "$live" \
    --argjson t "$targets" \
    --argjson ws "$(niri msg --json workspaces)" '
    ([$t[] | if (.lane // null) != null then .lane else (.laneIdx | tostring) end] | unique) as $refs
    | ($ws | map({key: (.id | tostring), value: (.name // (.idx | tostring))}) | from_entries) as $wsRef
    # $win is bound before the pipe for the reason the missing pass documents below:
    # inside `$refs | index(...)` the input is $refs, so a bare .workspace_id would be
    # read off the array rather than off the window.
    | ($w | map(. as $win
                | {key: ($win.id | tostring),
                   value: (($refs | index($wsRef[($win.workspace_id | tostring)] // "")) != null)})
       | from_entries)')

  local missing
  missing=$(jq -n --argjson t "$targets" --argjson w "$live" \
    --argjson pre "$pre_ids" --argjson onLane "$on_lane" '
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
                | select(.id as $wid | ($used | index($wid)) == null)
                | select((.id as $i | ($pre | index($i)) == null)
                         or ($onLane[(.id | tostring)] == true)
                         or ((.title // "") == $x.title))] ) as $pool
      | ( ([$pool[] | select((.title // "") == $x.title)] | .[0]) // ($pool | .[0]) ) as $hit
      | if $hit == null
        then .missing += [$x]
        else .used += [$hit.id]
        end)
    | .missing
  ')

  local nmissing
  nmissing=$(echo "$missing" | jq 'length')

  # --plan: say what a plain restore would do, as JSON, and stop before anything
  # moves. The placement preview runs the SAME greedy assignment as the real
  # restore over the windows open right now, so the preview names exactly what
  # would be touched; `spawn` is the missing set that has a launch command, and
  # `unmatched` the remainder a restore would report rather than fake.
  if [ "$plan" = 1 ]; then
    jq -n --argjson t "$targets" --argjson missing "$missing" --argjson w "$live" \
      --argjson pre "$pre_ids" --argjson onLane "$on_lane" '
      reduce ($t[]) as $x ({used: [], place: []};
        .used as $used
        | ( [$w[] | select((.app_id // "?") == $x.app)
                  | select(.id as $wid | ($used | index($wid)) == null)
                  | select((.id as $i | ($pre | index($i)) == null)
                           or ($onLane[(.id | tostring)] == true)
                           or ((.title // "") == $x.title))] ) as $pool
        | ( ([$pool[] | select((.title // "") == $x.title)] | .[0]) // ($pool | .[0]) ) as $hit
        | if $hit == null then .
          else .used += [$hit.id]
             | .place += [{id: $hit.id, app: $x.app, title: ($hit.title // ""),
                           to: ($x.lane // ($x.laneIdx | tostring)),
                           col: $x.col, row: $x.row, floating: $x.floating}]
          end)
      | {
          place: .place,
          spawn: [$missing[] | select((.launch.argv // .launch.exec // .launch.desktop // null) != null)
                             | {app, title,
                                argv: (.launch.argv // .launch.exec // ["gtk-launch", .launch.desktop]),
                                to: (.lane // (.laneIdx | tostring)), col, row}],
          unmatched: [$missing[] | select((.launch.argv // .launch.exec // .launch.desktop // null) == null)
                                 | {app, title}],
          total: ($t | length)
        }'
    return 0
  fi

  # Windows spawned for a target, as tix -> window id. Populated only for applications
  # this restore opens more than once.
  local BOUND="{}"

  if [ "$spawn" = 1 ] && [ "$nmissing" -gt 0 ]; then
    local spawned=0 skipped=0 i

    # Two windows of one application are indistinguishable to the matcher below: same
    # app_id, and a window that has just been spawned has not settled on its title yet.
    # Without a binding, the terminal restored for one lane can be placed on another and
    # the directory this went to the trouble of capturing lands in the wrong window. So
    # applications wanted more than once are spawned one at a time and claimed as they
    # appear. Everything unique is left to the matcher, which keeps a slow application
    # off the critical path.
    local dup_apps
    dup_apps=$(echo "$missing" | jq -r '[.[].app] | group_by(.) | map(select(length > 1) | .[0]) | .[]')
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
           elif ($m.launch.exec // null) != null then $m.launch.exec
           elif ($m.launch.desktop // null) != null then ["gtk-launch", $m.launch.desktop]
           else [] end)
        | .[] | (., "\u0000")')
      if [ "${#argv[@]}" -eq 0 ]; then
        skipped=$((skipped + 1))
        continue
      fi
      argv[0]=$(runnable "${argv[0]}")

      local app tix
      app=$(echo "$missing" | jq -r --argjson i "$i" '.[$i].app')
      tix=$(echo "$missing" | jq -r --argjson i "$i" '.[$i].tix')

      if [ "$DRY" = 0 ] && printf '%s\n' "$dup_apps" | grep -qxF -- "$app"; then
        # Spawn alone and claim whatever window it produces. The wait is capped low on
        # purpose: an application that has not mapped a window in a second and a half is
        # slow enough that waiting would stall every window queued behind it, and one
        # that slow is nearly always a singleton the matcher can place unaided.
        local seen newid=""
        seen=$(niri msg --json windows | jq -c '[.[].id]')
        act spawn -- "${argv[@]}"
        flush_actions
        for _ in $(seq 1 15); do
          sleep 0.1
          newid=$(niri msg --json windows | jq -r --argjson b "$seen" --arg a "$app" '
            [.[] | select((.app_id // "?") == $a)
                 | select(.id as $i | ($b | index($i)) == null)] | .[0].id // empty')
          [ -z "$newid" ] || break
        done
        if [ -n "$newid" ]; then
          BOUND=$(echo "$BOUND" | jq --arg k "$tix" --argjson v "$newid" '.[$k] = $v')
        fi
      else
        act spawn -- "${argv[@]}"
      fi
      spawned=$((spawned + 1))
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
  plan=$(jq -n --argjson t "$targets" --argjson w "$live" --argjson bound "$BOUND" \
    --argjson pre "$pre_ids" --argjson onLane "$on_lane" '
    reduce ($t[]) as $x ({used: [], plan: []};
      .used as $used
      # A window spawned FOR this target wins outright. It is the only claim that does
      # not rest on app_id and title, which is exactly why it exists.
      | ($bound[($x.tix | tostring)] // null) as $pin
      | ( [$w[] | select(.id == $pin)
                | select(.id as $wid | ($used | index($wid)) == null)] | .[0] ) as $pinned
      # Same eligibility as the missing pass above: spawned here, already on one of the
      # lanes this preset owns, or still carrying the recorded title.
      | ( [$w[] | select((.app_id // "?") == $x.app)
                | select(.id as $wid | ($used | index($wid)) == null)
                | select((.id as $i | ($pre | index($i)) == null)
                         or ($onLane[(.id | tostring)] == true)
                         or ((.title // "") == $x.title))] ) as $pool
      | ( $pinned
          // ([$pool[] | select((.title // "") == $x.title)] | .[0])
          // ($pool | .[0]) ) as $hit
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
  # lane on its output. niri always keeps one empty lane at the end of every
  # output, so there is always something to name; set-workspace-name acts on the
  # focused lane, hence the focus/name pair.
  local existing focus_before ws_before
  existing=$(niri msg --json workspaces)
  ws_before=$(echo "$existing" | jq -r '[.[] | select(.is_focused)] | .[0].name // (.[0].idx | tostring) // ""')
  focus_before=$(echo "$live" | jq -r '[.[] | select(.is_focused)] | .[0].id // ""')

  local lane out
  while IFS=$'\t' read -r lane out; do
    [ -n "$lane" ] && [ "$lane" != "null" ] || continue
    if ! echo "$existing" | jq -e --arg n "$lane" 'any(.[]; .name == $n)' >/dev/null; then
      # Pick the trailing (empty) lane on the right output and name it.
      local target_idx
      target_idx=$(echo "$existing" | jq -r --arg o "$out" '[.[] | select(.output == $o)] | max_by(.idx) | .idx // empty')
      if [ -n "$target_idx" ]; then
        act focus-monitor "$out"
        act focus-workspace "$target_idx"
        act set-workspace-name "$lane"
        printf 'recreating lane %s on %s\n' "$lane" "$out"
      else
        # The recorded display is not connected; its windows stay where they are
        # (the move below no-ops on the unresolvable name, warn-not-refuse like the
        # host-mismatch check above).
        printf 'skipped lane %s — display %s is not connected; restore again when it returns\n' "$lane" "$out"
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
  # target lane stacked with another: moving a window to the lane it is already on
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
    # Columns (per lane) that hold more than one window and contain at least one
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
  #
  # niri stores a pixel size as a FIXED width or height and a percentage as a
  # PROPORTION, and the difference is the whole of this block.
  #
  # A window on a PARKED lane is on the 682x512 virtual output and is going to move to a
  # 2560x1440 one the moment its workspace is switched to. Writing pixels there pins it to
  # virtual-output dimensions that then survive the move: it cost a session of windows
  # 450px tall on a 1440px monitor before this was understood. So a parked lane gets a
  # proportional width and its height handed back to niri as automatic, which is what a
  # freshly opened window gets and what an evenly split column wants anyway.
  #
  # An unparked lane keeps pixels, which are exact and are the point of a preset, unless
  # the output is not the size it was measured on (a preset from another machine), where
  # the proportion is the only thing that can travel.
  local size_rows
  if [ "$DRY" = 1 ]; then
    size_rows=$(echo "$plan" | jq -r '.[] | "\(.id)\t\(.w // "null")\t\(.h // "null")"')
  else
    size_rows=$(jq -rn \
      --argjson plan "$plan" \
      --argjson capt "$(jq -c '.outputs // []' "$p")" \
      --argjson ws "$(niri msg --json workspaces)" \
      --argjson wins "$(niri msg --json windows)" \
      --argjson outs "$(niri msg --json outputs)" '
      ($capt | map({key: .name, value: .}) | from_entries) as $was
      | ($ws | map({key: (.id | tostring), value: .output}) | from_entries) as $wsOut
      | ($wins | map({key: (.id | tostring), value: (.workspace_id | tostring)}) | from_entries) as $winWs
      | $plan[]
      | . as $x
      | ($wsOut[$winWs[($x.id | tostring)] // ""] // $x.output) as $now
      | ($now == "DP-1") as $isParked
      | (($outs[$now].logical.width // null) == ($was[$x.output].width // null)
         and ($outs[$now].logical.width // null) != null) as $exactW
      | (($outs[$now].logical.height // null) == ($was[$x.output].height // null)
         and ($outs[$now].logical.height // null) != null) as $exactH
      | [ ($x.id | tostring),
          (if $isParked then (if $x.wpct == null then "null" else "\($x.wpct)%" end)
           elif $exactW or ($x.wpct == null) then (($x.w // "null") | tostring)
           else "\($x.wpct)%" end),
          (if $isParked then "auto"
           elif $exactH or ($x.hpct == null) then (($x.h // "null") | tostring)
           else "\($x.hpct)%" end)
        ] | @tsv')
  fi

  local wid w h
  while IFS=$'\t' read -r wid w h; do
    [ -n "$wid" ] || continue
    if [ "$w" != "null" ] && [ -n "$w" ]; then
      act set-window-width --id "$wid" "$w"
    fi
    case "$h" in
      auto) act reset-window-height --id "$wid" ;;
      "" | null) : ;;
      *) act set-window-height --id "$wid" "$h" ;;
    esac
  done <<< "$size_rows"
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

# ---------------------------------------------------------------- session

# The session snapshot is the same preset format, written on a timer and put back at
# login. It is NOT a preset: presets are authored config and live in the repo working
# tree (workspace-layout.nix explains the bucket call), and a file rewritten every two
# minutes by a timer would leave the repo permanently dirty. So it lives in state, where
# app state belongs, and `wslayout list` never shows it.
#
# What survives a reboot and what does not is worth being exact about, because the gap
# is not a bug anyone can fix here. Wayland has no session-management protocol: no
# compositor can ask a client to serialise itself, so nothing generic restores what was
# INSIDE a window. What comes back is every window, on the right lane of the right
# workspace, in the right column, at the right size, launched by the command that made it.
# Terminals additionally come back in the directory they were in (launch_hint). Anything
# beyond that is the application's own business: a browser restores its tabs because
# browsers do that, and an editor restores its buffers if it was told to.
readonly SESSION="$STATE/session.json"

# Refuses to overwrite a good snapshot with an empty one. Shutdown closes windows before
# it stops the timer, so without this the last save of every session records nothing and
# the login restore has nothing to do. One generation is kept for the same reason.
cmd_session_save() {
  need_niri
  local n
  n=$(niri msg --json windows | jq 'length')
  if [ "${n:-0}" -lt 1 ]; then
    printf 'session: nothing open, keeping the previous snapshot\n' >&2
    return 0
  fi
  # A restore in flight moves windows one at a time, so a save landing in the middle of
  # one records a layout that never existed. The lock is advisory and skipping is right:
  # another save is two minutes away.
  if [ -e "$STATE/restore.lock" ]; then
    printf 'session: a restore is running, skipping this save\n' >&2
    return 0
  fi
  mkdir -p "$STATE"
  [ -f "$SESSION" ] && cp -f "$SESSION" "$SESSION.prev"
  cmd_capture session --all >/dev/null
  printf 'session: saved %s window(s)\n' "$n"
}

cmd_session_restore() {
  local force=0
  [ "${1:-}" = "--force" ] && force=1
  # Not an error. A first boot after switching this on has nothing to put back, and the
  # login service should not report a failure for the ordinary case.
  if [ ! -f "$SESSION" ]; then
    printf 'session: no snapshot yet, nothing to restore\n'
    return 0
  fi
  need_niri

  # Once per login. The service is Restart=on-failure and a hand-run restore is a
  # deliberate act, so the stamp lives in the runtime dir and dies with the session.
  local stamp="${XDG_RUNTIME_DIR:-/tmp}/wslayout-session-restored"
  if [ "$force" = 0 ] && [ -e "$stamp" ]; then
    printf 'session: already restored this login (--force to do it again)\n'
    return 0
  fi

  # Wait for the workspaces plugin to bootstrap, which means ONE anchor, not the snapshot's
  # count. Workspaces last a single niri session and a session opens with one of them
  # (niri-desktops/plugin/Main.qml, resetForFreshSession), so waiting for the full count
  # would sit here until the timeout at every login and then restore anyway.
  #
  # One anchor is the gate that matters: it says the plugin is up and has taken the
  # trailing lane it wanted, and restoring before that races it for the same
  # lane. The snapshot's other workspaces come back on their own, because their lanes
  # are recreated below under their "desk:<label>·<n>" names and the plugin reads a lane
  # name as proof the workspace exists. With the plugin off the restore still goes ahead: a
  # desktop-less restore is the soft-mode case and works (wslayout.sh header).
  local want have i
  want=$(jq -r '[.desktops[].label] | length' "$SESSION" 2>/dev/null || echo 0)
  if [ "${want:-0}" -gt 0 ]; then
    for i in $(seq 1 30); do
      have=$(niri msg --json workspaces | jq '[.[] | select((.name // "") | startswith("desk:") and (contains("·") | not))] | length')
      [ "${have:-0}" -lt 1 ] || break
      sleep 1
    done
    if [ "${have:-0}" -lt 1 ]; then
      printf 'session: no desktop anchor came up in 30s, restoring without desktops\n' >&2
    else
      # The first anchor appearing is the plugin at its BUSIEST, not at rest: it has just
      # named the trailing lane and still has to park it, after which niri spawns a
      # fresh trailing lane. Recreating lanes below names trailing lanes too, so
      # starting here means both sides reaching for the same one and a lane or an anchor
      # losing its name. With one anchor as the gate, this settle has to be asked
      # for explicitly; nothing else supplies it.
      sleep 2
    fi
  fi

  mkdir -p "$STATE"
  : > "$STATE/restore.lock"
  # shellcheck disable=SC2064  # $STATE is wanted at trap-setting time, not at exit
  trap "rm -f '$STATE/restore.lock'" EXIT
  touch "$stamp"
  cmd_restore session
  rm -f "$STATE/restore.lock"
}

# ---------------------------------------------------------------- undo close

# Reopening the last closed window, the Ctrl+Shift+T of the workspace.
#
# It needs a daemon because the answer must be known BEFORE the window dies. By the time
# niri reports WindowClosed the process is gone, /proc with it, and nothing is left to
# say what the window was. So `wslayout track` follows the event stream and keeps a
# record per live window, and closing one moves that record onto a stack.
#
# The launch command is resolved once per window, when it first appears. The directory
# is refreshed on every update, which for a terminal means every title change, which is
# every cd: the stack ends up holding where the terminal was when it died, not where it
# started.
readonly UNDO="$STATE/undo-stack.json"
readonly UNDO_DEPTH=20

cmd_track() {
  need_niri
  mkdir -p "$STATE"
  [ -f "$UNDO" ] || echo '[]' > "$UNDO"

  declare -A W_APP W_TITLE W_WS W_ARGV W_EXEC W_DESKTOP W_LAYOUT
  declare -A WS_NAME

  # One jq for the whole stream, so bash only ever sees lines it cares about, already
  # flattened to fields. The alternative, a jq per event, spawns a process every time a
  # terminal changes its title.
  #
  # Records are unit-separator (0x1f) delimited, NOT tab. Tab is IFS whitespace, so bash
  # `read` collapses runs of it and a record with EMPTY fields shifted everything after
  # them left: a floating window (null pos_in_scrolling_layout) recorded its pixel size
  # in its column fields, which is defect 6 of
  # subsystems/recovery/2026-08-16_session-recovery-plan.md. A non-whitespace delimiter
  # preserves empty fields, and the free-text fields (title, lane name) have control
  # characters scrubbed in jq so neither can smuggle a separator or a newline.
  local kind a b c d e f g h i
  while IFS=$'\x1f' read -r kind a b c d e f g h i; do
    case "$kind" in
      open)
        W_APP[$a]="$b"; W_TITLE[$a]="$c"; W_WS[$a]="$e"
        # The open event carries the layout too, so a window that opens and is closed
        # again without ever moving still knows its column and size. Relying on
        # WindowLayoutsChanged alone would leave those null for exactly that case.
        W_LAYOUT[$a]="$f:$g:$h:$i"
        # Resolved once: argv and the .desktop entry do not change while a window lives,
        # and re-resolving on every title change would run several jq calls per keystroke
        # in a terminal.
        if [ -z "${W_ARGV[$a]:-}" ]; then
          scan_shared_pids
          local hint
          hint=$(launch_hint "$b" "$d")
          W_ARGV[$a]=$(echo "$hint" | jq -c '.argv // null' 2>/dev/null || echo null)
          W_EXEC[$a]=$(echo "$hint" | jq -c '.exec // null' 2>/dev/null || echo null)
          W_DESKTOP[$a]=$(echo "$hint" | jq -r '.desktop // ""' 2>/dev/null || echo "")
        fi
        # Cheap enough to redo every time: one readlink through /proc.
        if [ -n "${W_ARGV[$a]:-}" ] && [ "${W_ARGV[$a]}" != "null" ]; then
          local cwd flag
          cwd=$(terminal_cwd "$d")
          if [ -n "$cwd" ]; then
            flag=$(cwd_flag "$b" "$cwd")
            if [ -n "$flag" ]; then
              W_ARGV[$a]=$(echo "${W_ARGV[$a]}" | jq -c --arg f "$flag" '
                map(select(startswith("--working-directory") | not)) | [.[0], $f] + .[1:]')
            fi
          fi
        fi
        ;;
      close)
        [ -n "${W_APP[$a]:-}" ] || continue
        local col="" row="" ww="" wh=""
        if [ -n "${W_LAYOUT[$a]:-}" ]; then
          IFS=: read -r col row ww wh <<< "${W_LAYOUT[$a]}"
        fi
        push_undo "${W_APP[$a]}" "${W_TITLE[$a]:-}" "${WS_NAME[${W_WS[$a]:-}]:-}" \
          "${W_ARGV[$a]:-null}" "${W_EXEC[$a]:-null}" "${W_DESKTOP[$a]:-}" \
          "$col" "$row" "$ww" "$wh"
        unset "W_APP[$a]" "W_TITLE[$a]" "W_WS[$a]" "W_ARGV[$a]" "W_EXEC[$a]" \
              "W_DESKTOP[$a]" "W_LAYOUT[$a]"
        ;;
      wsclear) WS_NAME=() ;;
      ws) WS_NAME[$a]="$b" ;;
      layout) W_LAYOUT[$a]="$b:$c:$d:$e" ;;
    esac
  done < <(niri msg --json event-stream | jq --unbuffered -r '
    def clean: tostring | gsub("[[:cntrl:]]"; " ");
    def rec: join("\u001f");
    def wrow: ["open", (.id | tostring), (.app_id // "?"), (.title // "" | clean),
               (.pid // "" | tostring), (.workspace_id // "" | tostring),
               (.layout.pos_in_scrolling_layout[0] // "" | tostring),
               (.layout.pos_in_scrolling_layout[1] // "" | tostring),
               (.layout.window_size[0] // "" | tostring),
               (.layout.window_size[1] // "" | tostring)] | rec;

    # WindowsChanged is the whole window list, sent once when the stream opens. Without
    # it the tracker only ever learns about windows that open or change AFTER it starts,
    # so closing anything that was already on screen at login would record nothing.
    if has("WindowsChanged") then .WindowsChanged.windows[] | wrow
    elif has("WindowOpenedOrChanged") then .WindowOpenedOrChanged.window | wrow
    elif has("WindowClosed") then ["close", (.WindowClosed.id | tostring)] | rec
    elif has("WorkspacesChanged") then
      (["wsclear"] | rec),
      (.WorkspacesChanged.workspaces[]
       | ["ws", (.id | tostring), (.name // (.idx | tostring) | clean)] | rec)
    # Carries only the windows that moved or resized, not the whole layout, so these
    # accumulate into a per-window map rather than replacing one.
    elif has("WindowLayoutsChanged") then
      .WindowLayoutsChanged.changes[]
      | ["layout", (.[0] | tostring),
         (.[1].pos_in_scrolling_layout[0] // "" | tostring),
         (.[1].pos_in_scrolling_layout[1] // "" | tostring),
         (.[1].window_size[0] // "" | tostring),
         (.[1].window_size[1] // "" | tostring)] | rec
    else empty end')
}

push_undo() {
  local app="$1" title="$2" ws="$3" cmdline="$4" dexec="$5" desktop="$6"
  local col="$7" row="$8" w="$9" h="${10}"
  local tmp
  tmp=$(mktemp "$STATE/undo.XXXXXX") || return 0
  if jq -c --arg app "$app" --arg title "$title" --arg ws "$ws" \
     --argjson argv "${cmdline:-null}" --argjson exec "${dexec:-null}" --arg desktop "$desktop" \
     --arg col "$col" --arg row "$row" --arg w "$w" --arg h "$h" \
     --arg stamp "$(date -Iseconds)" --argjson depth "$UNDO_DEPTH" '
    [{app: $app, title: $title, workspace: $ws, argv: $argv, exec: $exec,
      desktop: (if $desktop == "" then null else $desktop end),
      col: ($col | if . == "" then null else tonumber end),
      row: ($row | if . == "" then null else tonumber end),
      w: ($w | if . == "" then null else tonumber end),
      h: ($h | if . == "" then null else tonumber end),
      closed: $stamp}] + . | .[0:$depth]
  ' "$UNDO" > "$tmp" 2>/dev/null; then
    mv -f "$tmp" "$UNDO"
  else
    rm -f "$tmp"
  fi
}

cmd_undo() {
  case "${1:-}" in
    --list)
      [ -f "$UNDO" ] || die "nothing has been closed yet"
      jq -r '
        if length == 0 then "nothing closed yet"
        else to_entries[] | "\(.key + 1)\t\(.value.app)\t\(.value.workspace // "-")\t\(.value.title)"
        end' "$UNDO" | column -t -s $'\t'
      return 0
      ;;
    --clear) echo '[]' > "$UNDO"; printf 'undo history cleared\n'; return 0 ;;
  esac

  [ -f "$UNDO" ] || die "nothing has been closed yet (is wslayout-track running?)"
  need_niri
  local top
  top=$(jq -c '.[0] // empty' "$UNDO")
  [ -n "$top" ] || die "nothing left to reopen"

  local -a argv=()
  local part
  while IFS= read -r -d '' part; do
    argv+=("$part")
  done < <(printf '%s' "$top" | jq -j '
    (if (.argv // null) != null then .argv
     elif (.exec // null) != null then .exec
     elif (.desktop // null) != null then ["gtk-launch", .desktop]
     else [] end) | .[] | (., "\u0000")')
  [ "${#argv[@]}" -gt 0 ] || die "no launch command was recorded for that window"
  argv[0]=$(runnable "${argv[0]}")

  local app seen newid="" i
  app=$(printf '%s' "$top" | jq -r '.app')
  seen=$(niri msg --json windows | jq -c '[.[].id]')
  niri msg action spawn -- "${argv[@]}" >/dev/null 2>&1 \
    || die "could not spawn: ${argv[*]}"

  # Five seconds, not the second and a half a restore allows: this is one window and the
  # user is watching it, so waiting beats giving up and leaving it wherever it lands.
  for i in $(seq 1 50); do
    sleep 0.1
    newid=$(niri msg --json windows | jq -r --argjson b "$seen" --arg a "$app" '
      [.[] | select((.app_id // "?") == $a)
           | select(.id as $i | ($b | index($i)) == null)] | .[0].id // empty')
    [ -z "$newid" ] || break
  done

  # Pop only once the window exists. A spawn that never mapped is worth retrying, and a
  # popped stack would have thrown the record away.
  local tmp
  tmp=$(mktemp "$STATE/undo.XXXXXX")
  if jq -c '.[1:]' "$UNDO" > "$tmp"; then
    mv -f "$tmp" "$UNDO"
  else
    rm -f "$tmp"
  fi

  if [ -z "$newid" ]; then
    printf 'reopened %s (it did not map a window in time, so it is wherever it opened)\n' "$app"
    return 0
  fi

  DRY=0
  ACTIONS=()
  local ws col w h
  ws=$(printf '%s' "$top" | jq -r '.workspace // ""')
  col=$(printf '%s' "$top" | jq -r '.col // ""')
  w=$(printf '%s' "$top" | jq -r '.w // ""')
  h=$(printf '%s' "$top" | jq -r '.h // ""')

  # Only onto a lane that still exists. Recreating one would resurrect a lane the
  # user closed on purpose, which is a bigger claim than "put my window back".
  #
  # Focus follows the window only when its lane is on screen. A parked lane belongs to a
  # hidden workspace, and switching workspaces is a bigger move than the one that was asked
  # for: the window still goes back where it lived, and it is waiting there when that
  # workspace comes up.
  local ws_out follow="true"
  if [ -n "$ws" ]; then
    ws_out=$(niri msg --json workspaces | jq -r --arg n "$ws" '[.[] | select(.name == $n)][0].output // ""')
    case "$ws_out" in
      DP-1) follow="false" ;;
      "") follow="true" ;;
    esac
  fi

  if [ -n "$ws" ] && [ -n "$ws_out" ]; then
    act move-window-to-workspace --window-id "$newid" --focus "$follow" "$ws"
    # move-column-to-index acts on the FOCUSED column, so restoring the column position
    # means focusing the window, which on a parked lane is the very workspace switch this
    # is avoiding. On a hidden workspace the window goes back to the lane and takes the
    # last column; the alternative costs more than it buys.
    if [ -n "$col" ] && [ "$follow" = "true" ]; then
      act focus-window --id "$newid"
      act move-column-to-index "$col"
    fi
  fi
  if [ -n "$w" ]; then
    act set-window-width --id "$newid" "$w"
  fi
  if [ -n "$h" ]; then
    act set-window-height --id "$newid" "$h"
  fi
  if [ "$follow" = "true" ]; then
    act focus-window --id "$newid"
  fi
  flush_actions

  printf 'reopened %s%s%s\n' "$app" \
    "$([ -n "$ws" ] && printf ' on %s' "$ws" || true)" \
    "$([ "$follow" = "false" ] && printf ' (a hidden workspace; it is waiting there)' || true)"
}

# ---------------------------------------------------------------- workspace bookkeeping

# Thin pass-throughs to the workspaces plugin's manager verbs (niri-desktops/plugin/
# Main.qml, the IpcHandler). The plugin owns every label, order and membership
# mutation; these wrappers exist so the verbs are scriptable and testable from a
# terminal, and so the window (Store.qml) has one spelling for them. Free-text
# arguments are URI-encoded here because the ipc transport splits an argument on
# spaces and mangles brackets; the plugin decodes with a raw fallback.
#
# The plugin answers one line: "ok", "busy", or "refused: <reason>". It is echoed
# verbatim and only "ok" exits 0, so a caller can branch without parsing.
#
# noctalia-shell resolves from the ambient PATH on purpose (it is the session's
# shell binary, not a runtime input); without a Noctalia session there is no
# workspaces plugin to talk to and the die says so.

ipc_verb() {
  command -v noctalia-shell >/dev/null 2>&1 || die "noctalia-shell not on PATH (is this a Noctalia session?)"
  local out
  out=$(noctalia-shell ipc call plugin:sc-niri-desktops "$@" 2>/dev/null) || out=""
  [ -n "$out" ] || die "no answer from the niri-desktops plugin (is it enabled?)"
  printf '%s\n' "$out"
  [ "$out" = "ok" ]
}

uri_arg() {
  jq -rn --arg s "$1" '$s|@uri'
}

# A --display flag scopes a positional reference to another display's set: the
# plugin addresses those as qualified labels ("2@DP-2"), and the primary set stays
# the bare form so every existing caller is unchanged.
qual_pos() {
  # $1 position, $2 display key ("" = primary)
  if [ -n "${2:-}" ]; then
    printf '%s@%s' "$1" "$2"
  else
    printf '%s' "$1"
  fi
}

cmd_desktop() {
  case "${1:-}" in
    move)
      shift
      local dmf="" dmt="" dmd=""
      while [ $# -gt 0 ]; do
        case "$1" in
          --display) shift; dmd="${1:-}" ;;
          -*) die "unknown flag for desktop move: $1" ;;
          *)
            if [ -z "$dmf" ]; then dmf="$1"
            elif [ -z "$dmt" ]; then dmt="$1"
            else die "desktop move takes <from> <to> [--display <output>]"
            fi
            ;;
        esac
        shift
      done
      [ -n "$dmf" ] && [ -n "$dmt" ] || die "usage: wslayout desktop move <from> <to> [--display <output>]"
      ipc_verb moveDesktop "$(qual_pos "$dmf" "$dmd")" "$(qual_pos "$dmt" "$dmd")"
      ;;
    new)
      shift
      local dnk="" dnr="" dnd=""
      while [ $# -gt 0 ]; do
        case "$1" in
          --display) shift; dnd="${1:-}" ;;
          --for-window) shift; dnk="window"; dnr="${1:-}" ;;
          --with-workspace) shift; dnk="lane"; dnr="$(uri_arg "${1:-}")" ;;
          *) die "usage: wslayout desktop new [--for-window <id> | --with-workspace <name>] [--display <output>]" ;;
        esac
        shift
      done
      if [ -n "$dnd" ]; then
        ipc_verb createDesktopOn "$dnd" "$dnk" "$dnr"
      else
        ipc_verb createDesktop "$dnk" "$dnr"
      fi
      ;;
    close)
      shift
      local dcp="" dcd=""
      while [ $# -gt 0 ]; do
        case "$1" in
          --display) shift; dcd="${1:-}" ;;
          -*) die "unknown flag for desktop close: $1" ;;
          *)
            [ -z "$dcp" ] || die "desktop close takes <position> [--display <output>]"
            dcp="$1"
            ;;
        esac
        shift
      done
      [ -n "$dcp" ] || die "usage: wslayout desktop close <position> [--display <output>]"
      # The gesture-grade cascade (asks windows to close, removes when empty); it
      # answers nothing, and the map is the progress display.
      command -v noctalia-shell >/dev/null 2>&1 || die "noctalia-shell not on PATH (is this a Noctalia session?)"
      noctalia-shell ipc call plugin:sc-niri-desktops closeDesktop "$(qual_pos "$dcp" "$dcd")" >/dev/null 2>&1 || true
      echo "asked"
      ;;
    *) die "desktop takes: move <from> <to> | new [...] | close <position>" ;;
  esac
}

cmd_lane() {
  case "${1:-}" in
    move)
      shift
      local lname="" ldesk="" lpos="" ldisp=""
      while [ $# -gt 0 ]; do
        case "$1" in
          --position) shift; lpos="${1:-}" ;;
          --display) shift; ldisp="${1:-}" ;;
          -*) die "unknown flag for lane move: $1" ;;
          *)
            if [ -z "$lname" ]; then lname="$1"
            elif [ -z "$ldesk" ]; then ldesk="$1"
            else die "lane move takes <lane-name> <workspace> [--position N] [--display <output>]"
            fi
            ;;
        esac
        shift
      done
      [ -n "$lname" ] && [ -n "$ldesk" ] || die "usage: wslayout lane move <lane-name> <workspace> [--position N] [--display <output>]"
      ipc_verb moveLane "$(uri_arg "$lname")" "$(qual_pos "$ldesk" "$ldisp")" "$lpos"
      ;;
    order)
      shift
      local odesk="" odisp=""
      while [ $# -gt 0 ]; do
        case "$1" in
          --display) shift; odisp="${1:-}"; shift ;;
          *) break ;;
        esac
      done
      odesk="${1:-}"
      shift || true
      [ -n "$odesk" ] && [ $# -gt 0 ] || die "usage: wslayout lane order [--display <output>] <workspace> <lane-name>..."
      local ojson
      ojson=$(printf '%s\n' "$@" | jq -R . | jq -sc .)
      ipc_verb reorderLanes "$(qual_pos "$odesk" "$odisp")" "$(uri_arg "$ojson")"
      ;;
    close)
      shift
      [ $# -eq 1 ] || die "usage: wslayout lane close <lane-name>"
      ipc_verb closeWorkspace "$(uri_arg "$1")"
      ;;
    *) die "lane takes: move <lane-name> <workspace> [--position N] | order <workspace> <name>... | close <name>" ;;
  esac
}

cmd_window() {
  case "${1:-}" in
    send)
      shift
      local wsw="" wsd="" wsdisp=""
      while [ $# -gt 0 ]; do
        case "$1" in
          --display) shift; wsdisp="${1:-}" ;;
          -*) die "unknown flag for window send: $1" ;;
          *)
            if [ -z "$wsw" ]; then wsw="$1"
            elif [ -z "$wsd" ]; then wsd="$1"
            else die "window send takes <window-id> <workspace> [--display <output>]"
            fi
            ;;
        esac
        shift
      done
      [ -n "$wsw" ] && [ -n "$wsd" ] || die "usage: wslayout window send <window-id> <workspace> [--display <output>]"
      ipc_verb sendWindowTo "$wsw" "$(qual_pos "$wsd" "$wsdisp")"
      ;;
    newlane)
      shift
      [ $# -eq 1 ] || die "usage: wslayout window newlane <window-id>"
      ipc_verb newLaneFor "$1"
      ;;
    *) die "window takes: send <window-id> <workspace> | newlane <window-id>" ;;
  esac
}

# The recovery area from a terminal: what is waiting, bring a whole retired set
# back to a display, or lift one workspace of a record into a live set. Same
# ok/busy/refused contract as the other plugin verbs.
cmd_recover() {
  case "${1:-}" in
    list)
      shift
      command -v noctalia-shell >/dev/null 2>&1 || die "noctalia-shell not on PATH (is this a Noctalia session?)"
      noctalia-shell ipc call plugin:sc-niri-desktops recoveryState 2>/dev/null | jq . 2>/dev/null \
        || die "no answer from the niri-desktops plugin (is it enabled?)"
      ;;
    restore)
      shift
      local rrk="" rrt=""
      while [ $# -gt 0 ]; do
        case "$1" in
          --to) shift; rrt="${1:-}" ;;
          -*) die "unknown flag for recover restore: $1" ;;
          *)
            [ -z "$rrk" ] || die "recover restore takes <recKey> [--to <output>]"
            rrk="$1"
            ;;
        esac
        shift
      done
      [ -n "$rrk" ] || die "usage: wslayout recover restore <recKey> [--to <output>]"
      # Default target: the display the set came from (the part before the ~).
      [ -n "$rrt" ] || rrt="${rrk%%~*}"
      ipc_verb restoreSet "$rrk" "$rrt"
      ;;
    workspace)
      shift
      local rwk="" rwl="" rwt=""
      while [ $# -gt 0 ]; do
        case "$1" in
          --to) shift; rwt="${1:-}" ;;
          -*) die "unknown flag for recover workspace: $1" ;;
          *)
            if [ -z "$rwk" ]; then rwk="$1"
            elif [ -z "$rwl" ]; then rwl="$1"
            else die "recover workspace takes <recKey> <label> [--to <display>]"
            fi
            ;;
        esac
        shift
      done
      [ -n "$rwk" ] && [ -n "$rwl" ] || die "usage: wslayout recover workspace <recKey> <label> [--to <display>]"
      [ -n "$rwt" ] || rwt="${rwk%%~*}"
      ipc_verb recoverWorkspace "$rwk" "$rwl" "$rwt"
      ;;
    *) die "recover takes: list | restore <recKey> [--to <output>] | workspace <recKey> <label> [--to <display>]" ;;
  esac
}

# ---------------------------------------------------------------- barstate

# One tab-separated line for the System Settings rollup (system-settings barstate),
# in this order:
#
#   running  workspaces  lanes  windows  parked  sets  recovery  activeDesktop
#
# `running` is a vestige of the retired bar capsule: no standalone wslayout window
# exists any more, so it reads 0, and it stays only so the line's shape is stable
# for every consumer. It is asked of Quickshell's instance registry, NOT pgrep: a
# `pgrep -f` for the command line also matches any shell that merely MENTIONS it,
# including the one running the check. It comes first deliberately: it is the one
# field that still has a value when niri is not answering IPC, so live_model dying
# leaves it printed and the rest empty, which a consumer reads as "answered, layout
# unknown" rather than throwing the line away.
#
# activeDesktop is last because it is the only free-text field; empty means no workspace is
# marked active, which is a real state and not an error.
cmd_barstate() {
  local running=0
  if qs -c wslayout list 2>/dev/null | grep -q 'Process ID:'; then
    running=1
  fi
  printf '%s\t' "$running"
  # `|| true` twice over: errexit plus pipefail would otherwise let a niri that is not
  # answering kill the whole command, taking the liveness bit that already printed with it.
  { live_model 2>/dev/null || true; } | jq -r '
    [ (.stats.desktops // 0),
      (.stats.lanes // 0),
      (.stats.windows // 0),
      (.stats.parked // 0),
      (.stats.sets // 1),
      (.stats.recovery // 0),
      (([.desktops[]? | select(.active) | .display][0]) // "")
    ] | @tsv' 2>/dev/null || true
}

# ---------------------------------------------------------------- gui

cmd_gui() {
  # The window merged into System Settings (desktop/system-settings/); the verb
  # survives so muscle memory and scripts keep working, landing on this tool's
  # section of the one window.
  command -v system-settings >/dev/null 2>&1 ||
    die "system-settings not on PATH; is my.desktop.systemSettings wired and switched?"
  exec system-settings gui workspaces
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
                          [--plan]      print what a restore would do, as JSON
  wslayout delete <name>              remove a saved layout

  wslayout desktop move <from> <to>   reorder a desktop; labels renumber to match
  wslayout desktop new                create a desktop in the background
              [--for-window <id>]       ...seeded with a window
              [--with-workspace <name>] ...adopting a workspace
  wslayout desktop close <position>   ask its windows to close; removes when empty
  wslayout lane move <name> <workspace> move a workspace to another desktop
                     [--position N]
  wslayout lane order <workspace> <name>...  set a desktop's workspace order
  wslayout lane close <name>          close its windows; on an empty one, remove it
  wslayout window send <id> <workspace> send a window to a desktop
  wslayout window newlane <id>        send a window to a fresh workspace here

  Every positional verb above also takes --display <output> to aim at another
  display's own workspace set (each online display carries one; the bare form is
  the primary display). desktop new --display creates in that display's set.

  wslayout recover list               what offline displays left in the recovery area
  wslayout recover restore <recKey>   bring a whole retired set back
              [--to <output>]           ...to a different display
  wslayout recover workspace <recKey> <label>  lift one retired workspace
              [--to <display>]          ...into that display's live set

  The verbs above go through the desktops plugin, which owns the bookkeeping.
  They answer ok, busy (retry), or refused: <reason>; only ok exits 0.
  wslayout gui                        open System Settings at the Workspaces section
  wslayout barstate                   one line for the bar capsule; see the function

  wslayout session save               snapshot every desktop (a timer does this for you)
  wslayout session restore [--force]  put the snapshot back (login does this for you)
  wslayout undo                       reopen the last window that was closed
  wslayout undo --list                what is on the reopen stack
  wslayout undo --clear               forget it
  wslayout track                      the daemon that watches for closing windows

Saved layouts live in the nixos repo, at
modules/features/desktop/niri/workspace-layout/presets/, reached through a symlink at
~/.local/state/wslayout/presets. They are version controlled: commit after saving one.

The session snapshot is not one of them. It is app state, rewritten every couple of
minutes, so it stays in ~/.local/state/wslayout/session.json and out of the repo. The
name "session" is reserved for it.

What a restore brings back: every window, on the right lane of the right desktop, in the
right column and at the right size, started by the command that made it, with terminals
in the directory they were in. What is INSIDE a window is up to the application, because
Wayland has no session protocol for a compositor to ask.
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
  desktop) shift; cmd_desktop "$@" ;;
  lane)    shift; cmd_lane "$@" ;;
  window)  shift; cmd_window "$@" ;;
  recover) shift; cmd_recover "$@" ;;
  session)
    shift || true
    case "${1:-}" in
      save)    shift; cmd_session_save "$@" ;;
      restore) shift; cmd_session_restore "$@" ;;
      *) die "session takes save or restore" ;;
    esac
    ;;
  track)   shift; cmd_track "$@" ;;
  undo)    shift; cmd_undo "$@" ;;
  gui)     shift; cmd_gui "$@" ;;
  barstate) shift; cmd_barstate "$@" ;;
  -h | --help | help) usage ;;
  *) die "unknown command: $1 (try --help)" ;;
esac
