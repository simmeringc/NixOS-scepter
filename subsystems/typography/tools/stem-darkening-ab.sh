#!/usr/bin/env bash
# Side-by-side A/B for FreeType stem darkening, without a rebuild or a relogin.
#
# There is no button that turns this on and off, and there cannot be one. FreeType reads
# FREETYPE_PROPERTIES once at library init, so a running process keeps whatever it started
# with. A separate process per setting is the only way to compare them, and that is what this
# does -- side by side for the eye, one after another in the same spot for the number.
#
# It only opens terminals because Ghostty is the only surface on this machine that honours
# the setting. Chromium (Brave, Obsidian) and Qt Quick (the bar, every shell app) set the
# FreeType properties programmatically at init and ignore the environment; GTK was measured
# on 2026-08-27 and does not honour it either. See
# subsystems/typography/2026-08-15_font-improvements.md, item 6.
#
# The windows carry Ghostty's real config, so what you are judging is your terminal rather
# than a mockup. The measuring verbs are the exception: they strip the background image and
# pin the padding, because a photo behind the glyphs makes the pixel diff meaningless.
#
#   stem-darkening-ab.sh                         darkening off vs on, 50/50, held open
#   stem-darkening-ab.sh measure                 darkening off vs on, measured properly
#   stem-darkening-ab.sh curve [A] [B]           two curves side by side, for the eye
#   stem-darkening-ab.sh curve-measure [A] [B]   two curves measured, one window, twice
#   stem-darkening-ab.sh close                   close any A/B windows left behind
#
# A and B are `off`, `stock`, `adobe`, `middle`, `lucidglyph`, or eight comma-separated
# integers, and default to stock and middle. `stock` means darkening on with no curve set,
# which is the real baseline; see the measured table below for why `adobe` is not.
#
# Neither window changes the session. Whatever the host has set stays set, and closing
# them leaves nothing behind.

set -euo pipefail

LEFT_CLASS="com.typography.abLeft"
RIGHT_CLASS="com.typography.abRight"
SOLO_CLASS="com.typography.abSolo"
SOLO_TITLE="measuring"

DARK_OFF="autofitter:no-stem-darkening=1 cff:no-stem-darkening=1 type1:no-stem-darkening=1 t1cid:no-stem-darkening=1"
DARK_ON="autofitter:no-stem-darkening=0 cff:no-stem-darkening=0 type1:no-stem-darkening=0 t1cid:no-stem-darkening=0"

# The curve is a piecewise-linear map from stem width to how much to thicken it: four
# (width, amount) points, both axes in 1000ths of a pixel, straight lines between them.
#
# MEASURED ON THIS MACHINE, 2026-08-27. Method: one window, captured repeatedly at a
# geometry that is locked across every capture, three rounds per setting, spread 0.00%.
# Ghostty at 11pt on a 4K panel at scale 1.5.
#
#   off                                        --
#   stock  (darkening on, no curve set)     - 0.3%   i.e. INDISTINGUISHABLE FROM OFF
#   adobe  500,400,1000,275,1667,275,2333,0 - 0.1%   also indistinguishable from off
#   middle 500,400,1000,375,2000,375,3000,0 +11.0%
#   lucid  500,0,1000,500,2500,500,4000,0   +34%
#
# THE HEADLINE, and it is not what this file said before: `no-stem-darkening=0` ON ITS OWN
# DOES NOTHING HERE. Whatever curve the autofitter falls back on when none is given produces
# no measurable darkening at this size, and so does the curve FreeType's documentation prints
# as the default. All of the effect comes from supplying an explicit curve. Enabling the
# toggle without setting `stemDarkening.curve` is a no-op, which is why the option carries an
# assertion saying so.
#
# Setting all four modules measures identically to setting `autofitter:` alone (+0.00%), so
# the extra three are harmless. They are kept for a CFF or Type 1 face arriving later.
#
# Two things this does NOT establish, both of which earlier versions of this file asserted
# without evidence: the stem width a terminal glyph lands on, and any mapping from a curve to
# a physical stem. The table is the measured effect of each string. Nothing more.
#
# FreeType documents four constraints -- x increasing, y decreasing, y <= 500, every slope
# shallower than -1 -- and lucidglyph's curve BREAKS the second, rising 0 -> 500. It is
# honoured anyway, which the +34% proves, but that is observed behaviour rather than a
# promise. `middle` satisfies all four and does not depend on the observation.
CURVE_STOCK=""   # the empty string means "set no darkening-parameters at all"
CURVE_ADOBE="500,400,1000,275,1667,275,2333,0"
CURVE_MIDDLE="500,400,1000,375,2000,375,3000,0"
CURVE_LUCIDGLYPH="500,0,1000,500,2500,500,4000,0"

die() { printf 'stem-darkening-ab: %s\n' "$*" >&2; exit 1; }

# A malformed curve is the quietest failure this tool can have: FreeType discards a property
# it cannot parse without a word, so the two windows come out identical and the run looks
# like "no effect" rather than "bad input". Reject it here instead.
resolve_curve() {
  local v
  case "$1" in
    stock)      printf '%s' "$CURVE_STOCK"; return 0 ;;
    adobe)      printf '%s' "$CURVE_ADOBE"; return 0 ;;
    middle)     printf '%s' "$CURVE_MIDDLE"; return 0 ;;
    lucidglyph) printf '%s' "$CURVE_LUCIDGLYPH"; return 0 ;;
    off)        printf '%s' "off"; return 0 ;;
    *)          v="$1" ;;
  esac
  case "$v" in
    *,*) : ;;
    *)   die "unknown curve '$v'; use off, stock, adobe, middle, lucidglyph, or eight comma-separated integers" ;;
  esac
  case "$v" in
    *[!0-9,]*) die "curve '$v' has a character that is not a digit or a comma" ;;
  esac
  local n; n="$(printf '%s' "$v" | tr -cd ',' | wc -c)"
  [ "$n" -eq 7 ] || die "curve '$v' has $((n + 1)) values; FreeType wants exactly 8"
  printf '%s' "$v"
}

# "off" disables darkening; an empty curve means darkening on with no curve set (stock);
# anything else is darkening on with that curve.
props_for() {
  case "$1" in
    off) printf '%s' "$DARK_OFF" ;;
    "")  printf '%s' "$DARK_ON" ;;
    *)   printf '%s autofitter:darkening-parameters=%s' "$DARK_ON" "$1" ;;
  esac
}

LEFT_PROPS="$DARK_OFF"
RIGHT_PROPS="$DARK_ON"
LEFT_LABEL="OFF"
RIGHT_LABEL="ON"
CURVE_L=""
CURVE_R=""

command -v ghostty  >/dev/null || die "ghostty is not on PATH"
command -v niri     >/dev/null || die "niri is not on PATH; this tool tiles through niri IPC"
command -v jq       >/dev/null || die "jq is not on PATH"
niri msg version >/dev/null 2>&1 || die "no niri compositor is answering IPC"

SAMPLE=""
SHOTS=""
KILL_ON_EXIT=0

# measure owns its windows and must not leave them behind when it aborts -- a size mismatch
# or a failed capture used to exit straight through the close calls under `set -e`. open and
# curve hand their windows to the reader, so they leave KILL_ON_EXIT at 0.
cleanup() {
  [ -n "$SAMPLE" ] && rm -rf "${SAMPLE:?}"
  [ -n "$SHOTS" ] && rm -rf "${SHOTS:?}"
  # By class, not by id: capture_once runs inside a command substitution, so any id it
  # recorded died with that subshell. The class is known here without asking it.
  [ "$KILL_ON_EXIT" = 1 ] && close_all >/dev/null 2>&1
  return 0
}
trap cleanup EXIT

count_windows() {
  niri msg --json windows \
    | jq --arg l "$LEFT_CLASS" --arg r "$RIGHT_CLASS" --arg s "$SOLO_CLASS" \
         '[.[] | select(.app_id == $l or .app_id == $r or .app_id == $s)] | length'
}

# The whole point of this tool is that you can trust the number it prints, and a leftover
# pair breaks exactly that: two windows would share an app_id, every lookup here takes the
# first match, and niri does not promise a stable order. The run would then compare one
# window from this invocation against one from the last and report it without complaint.
require_clean_slate() {
  local n; n="$(count_windows)"
  [ "$n" = 0 ] && return 0
  die "$n A/B window(s) are already open; run 'close' first (leaving them would silently mix
                     this run's windows with the last one's, because both use the same app_id)"
}

# The sample is the same bytes in both windows. It leads with prose at reading length,
# because that is where a weight change is felt rather than spotted, and ends with the
# cases that break first: small digits, punctuation runs, and dense symbol lines.
write_sample() {
  SAMPLE="$(mktemp -d)"
  cat >"$SAMPLE/text" <<'SAMPLE_EOF'

  %LABEL%

  The panel is 4K at scale 1.5, about 163 DPI effective, running grayscale
  antialiasing with hintslight. That is the same pipeline macOS has used since
  it dropped subpixel antialiasing in Mojave. What is being compared here is
  not that pipeline but one property inside it: whether FreeType thickens the
  stems as it rasterises, the way macOS does as part of its own rasterisation.
  Read this paragraph in both windows before looking at anything else. The
  effect is roughly a fifth more ink on this face, and a fifth is easy to see
  in a heading and hard to judge one word at a time.

  fn resolve(family: &str) -> Option<Face> {
      let pattern = FcNameParse(family.as_ptr())?;   // 0x1f2e3d4c
      config.substitute(&pattern, MatchPattern);     /* 1,048,576 */
      pattern.default_substitute();
      matches.iter().filter(|f| f.weight >= 400).next()
  }

  0123456789  O0 l1I| rn/m cl/d  .,;:!?  ->  =>  ==  !=  <=  >=  ::  ||  &&
  ILLEGIBLE at 8px: 1lI 0OQ 5S 2Z 8B  ...  ,,,  '''  """  ```  ~~~  ---

  JetBrainsMono Nerd Font 11pt, the face this terminal actually draws.

SAMPLE_EOF
}

# Ghostty is single-instance "detect" by default, which would hand the second launch to the
# already-running process and silently give it the session's environment instead of ours.
# Forcing it false is what makes this a real A/B rather than two identical windows.
spawn() {
  local class="$1" label="$2" props="$3"; shift 3
  local body="$SAMPLE/body-$class"
  awk -v l="$label" '{ gsub(/%LABEL%/, l); print }' "$SAMPLE/text" >"$body"
  FREETYPE_PROPERTIES="$props" setsid ghostty \
    --gtk-single-instance=false \
    --class="$class" \
    --title="$label" \
    "$@" \
    -e sh -c "cat \"\$1\"; printf '  [enter closes this window]  '; read -r _" sh "$body" \
    >/dev/null 2>&1 &
}

# niri assigns the window id, so there is nothing to predict: poll for the app_id and take
# what it reports. Ghostty maps its surface well after the process exists.
await_window() {
  local class="$1" i id
  for i in $(seq 1 60); do
    id="$(niri msg --json windows | jq -r --arg c "$class" 'map(select(.app_id==$c))|.[0].id // empty')"
    [ -n "$id" ] && { printf '%s' "$id"; return 0; }
    sleep 0.25
  done
  return 1
}

# Reads the environment back off the process rather than trusting that it was passed. This
# is the one check that catches a single-instance handoff, which produces two windows that
# look right, carry the session's settings, and differ by nothing.
verify_env() {
  local class="$1" want="$2" pid got
  for pid in $(pgrep -f -- "--class=$class" 2>/dev/null || true); do
    got="$(tr '\0' '\n' <"/proc/$pid/environ" 2>/dev/null | sed -n 's/^FREETYPE_PROPERTIES=//p' | head -1)"
    [ -n "$got" ] || continue
    [ "$got" = "$want" ] && return 0
    die "the $class window carries the wrong FreeType properties.
                     wanted: $want
                     got:    $got"
  done
  printf 'stem-darkening-ab: warning: could not read the environment of %s back\n' "$class" >&2
  return 0
}

# grim wants absolute logical coordinates. niri reports a window's position in two hops --
# the tile inside the workspace view, then the window inside its tile -- and the output's own
# logical origin sits under both. On this machine that origin is not decorative: the parking
# output lives at 20000,20000, so dropping it captures empty compositor space.
win_geom() {  # app_id -> "X,Y WxH"
  local class="$1" w ws out origin
  w="$(niri msg --json windows | jq -c --arg c "$class" 'map(select(.app_id==$c))|.[0]')"
  [ "$w" = "null" ] && return 1
  ws="$(printf '%s' "$w" | jq -r '.workspace_id')"
  out="$(niri msg --json workspaces | jq -r --argjson i "$ws" 'map(select(.id==$i))|.[0].output')"
  origin="$(niri msg --json outputs | jq -c --arg o "$out" '.[$o].logical | {x,y}')"
  printf '%s' "$w" | jq -r --argjson o "$origin" '
    .layout as $l
    | (($l.tile_pos_in_workspace_view[0] + $l.window_offset_in_tile[0] + $o.x) | round) as $x
    | (($l.tile_pos_in_workspace_view[1] + $l.window_offset_in_tile[1] + $o.y) | round) as $y
    | "\($x),\($y) \($l.window_size[0])x\($l.window_size[1])"'
}

even_split() {
  local id
  for id in "$@"; do
    niri msg action focus-window --id "$id" >/dev/null 2>&1 || true
    niri msg action set-column-width "50%" >/dev/null 2>&1 || true
  done
}

# Capped rather than open-ended: a locked niri session answers `niri msg action` with success
# while doing nothing, so an uncapped loop here would close-and-recheck the same window id
# forever at five calls a second.
close_all() {
  local class id n=0 i
  for class in "$LEFT_CLASS" "$RIGHT_CLASS" "$SOLO_CLASS"; do
    for i in $(seq 1 8); do
      id="$(niri msg --json windows | jq -r --arg c "$class" 'map(select(.app_id==$c))|.[0].id // empty')"
      [ -n "$id" ] || break
      niri msg action close-window --id "$id" >/dev/null 2>&1 || break
      n=$((n + 1)); sleep 0.2
    done
  done
  local left; left="$(count_windows)"
  printf 'closed %d A/B window(s)\n' "$n"
  if [ "$left" != 0 ]; then
    printf 'stem-darkening-ab: warning: %s still open. A locked session accepts close-window\n' "$left" >&2
    printf '                   and does nothing; unlock and re-run.\n' >&2
  fi
}

open_pair() {
  require_clean_slate
  write_sample
  spawn "$LEFT_CLASS" "$LEFT_LABEL" "$LEFT_PROPS" "$@"
  local l_id; l_id="$(await_window "$LEFT_CLASS")" || die "the $LEFT_LABEL window never appeared"
  spawn "$RIGHT_CLASS" "$RIGHT_LABEL" "$RIGHT_PROPS" "$@"
  local r_id; r_id="$(await_window "$RIGHT_CLASS")" || die "the $RIGHT_LABEL window never appeared"
  verify_env "$LEFT_CLASS" "$LEFT_PROPS"
  verify_env "$RIGHT_CLASS" "$RIGHT_PROPS"
  sleep 1
  even_split "$l_id" "$r_id"
  printf '%s %s\n' "$l_id" "$r_id"
}

# Capture ONE window twice, in sequence, at the same place -- not two windows side by side.
#
# Two windows cannot be compared pixel for pixel. They sit at different x, so their glyphs
# land on different subpixel phases and rasterise differently for reasons that have nothing
# to do with the setting under test. That confound is not small: measured side by side, the
# off/on pair read as "no difference", and the same comparison done sequentially reads
# +4.9%. Every number this tool printed before 2026-08-27 came from the side-by-side path and
# was wrong. The eye is fine with two windows -- `open` and `curve` still use them, because a
# human comparing weight is not counting pixels -- but the number needs one window.
capture_once() {  # $1=props $2=outfile -> prints the geometry it captured
  local props="$1" out="$2" id geom
  spawn "$SOLO_CLASS" "$SOLO_TITLE" "$props" \
    --background-image= --window-padding-x=12 --window-padding-y=12
  id="$(await_window "$SOLO_CLASS")" || die "the measurement window never appeared"
  verify_env "$SOLO_CLASS" "$props"
  sleep 1.5
  niri msg action focus-window --id "$id" >/dev/null 2>&1 || true
  sleep 0.8
  geom="$(win_geom "$SOLO_CLASS")" || die "the measurement window vanished before capture"
  case "$geom" in
    -*) die "the measurement window is off screen at $geom; close some columns and re-run" ;;
  esac
  grim -t ppm -g "$geom" "$out" || die "grim could not capture at $geom"
  niri msg action close-window --id "$id" >/dev/null 2>&1 || true
  sleep 1.5
  printf '%s' "$geom"
}

measure() {
  command -v grim >/dev/null || die "grim is not on PATH; needed for measure"
  KILL_ON_EXIT=1
  require_clean_slate
  write_sample
  SHOTS="$(mktemp -d)"

  # Alternate the two settings across rounds rather than doing all of A then all of B, so
  # that anything drifting over the run shows up as spread instead of as a difference. Two
  # rounds is enough to catch the failure that matters: a capture that landed somewhere else
  # is not a slightly different number, it is a wildly different one.
  local round geom prev=""
  for round in 1 2; do
    geom="$(capture_once "$LEFT_PROPS" "$SHOTS/left.$round.ppm")"
    [ -z "$prev" ] || [ "$geom" = "$prev" ] || die "the window moved between captures ($prev then $geom).
                     Every capture must be at one geometry; re-run without touching the desktop."
    prev="$geom"
    geom="$(capture_once "$RIGHT_PROPS" "$SHOTS/right.$round.ppm")"
    [ "$geom" = "$prev" ] || die "the window moved between captures ($prev then $geom).
                     Every capture must be at one geometry; re-run without touching the desktop."
  done

  python3 - "$SHOTS" "$LEFT_LABEL" "$RIGHT_LABEL" <<'PY'
import sys, os

SHOTS, LEFT, RIGHT = sys.argv[1], sys.argv[2], sys.argv[3]

def read_ppm(path):
    with open(path, "rb") as fh:
        data = fh.read()
    # P6 header: magic, width, height, maxval, then one whitespace byte, then RGB triples.
    fields, i = [], 2
    while len(fields) < 3:
        while data[i:i + 1].isspace():
            i += 1
        if data[i:i + 1] == b"#":
            while data[i:i + 1] not in (b"\n", b""):
                i += 1
            continue
        start = i
        while not data[i:i + 1].isspace():
            i += 1
        fields.append(int(data[start:i]))
    return fields[0], fields[1], data[i + 1:]

# Rec. 709 luma, integer weights. Ink is light-on-dark here, so more ink is more luma.
def luma(buf):
    return [(54 * buf[i] + 183 * buf[i + 1] + 19 * buf[i + 2]) >> 8 for i in range(0, len(buf), 3)]

# Ink is measured ABOVE the background, not above the darkest pixel in the frame. Subtracting
# a global minimum counts the whole background as ink, which makes the number depend on how
# much empty terminal is in shot. The background is whatever luma occurs most often, since a
# page of text is mostly not text -- and if that value is not the terminal's own background,
# the capture caught something else and must not be reported.
def measure_one(path):
    w, h, buf = read_ppm(path)
    vals = luma(buf)
    hist = [0] * 256
    for v in vals:
        hist[v] += 1
    bg = hist.index(max(hist))
    if not 20 <= bg <= 50:
        sys.exit(f"  capture {os.path.basename(path)} has background luma {bg}, which is not a\n"
                 f"  terminal background. Something other than the window was captured; re-run.")
    ink = sum(v - bg for v in vals if v > bg)
    lit = sum(1 for v in vals if v > bg + 3)
    return (w, h), bg, ink, lit

rounds = sorted({f.split(".")[1] for f in os.listdir(SHOTS)})
data = {}
for side in ("left", "right"):
    data[side] = [measure_one(os.path.join(SHOTS, f"{side}.{r}.ppm")) for r in rounds]

dims = {d[0] for side in data for d in data[side]}
if len(dims) != 1:
    sys.exit(f"  captures are different sizes ({dims}); re-run without resizing anything.")
(w, h) = dims.pop()

def report(side, name):
    inks = [d[2] for d in data[side]]
    mean = sum(inks) / len(inks)
    spread = (max(inks) - min(inks)) / mean * 100 if mean else 0.0
    print(f"  {name:<22} ink {mean:12.0f}   glyph px {data[side][0][3]:7d}   spread {spread:.2f}%")
    return mean, spread

print(f"  region {w}x{h}, background luma {data['left'][0][1]}, {len(rounds)} rounds each")
mean_l, spread_l = report("left", LEFT)
mean_r, spread_r = report("right", RIGHT)
delta = 100 * (mean_r - mean_l) / mean_l if mean_l else 0.0
noise = max(spread_l, spread_r)
print()
print(f"  {LEFT} -> {RIGHT}: {delta:+.2f}%")
print()
if abs(delta) <= noise:
    print(f"  NOT RESOLVABLE: the {abs(delta):.2f}% difference is inside the {noise:.2f}% run-to-run")
    print("  spread, so this run cannot tell the two settings apart. Close other windows and")
    print("  re-run; if the spread stays high, the geometry is not actually stable.")
elif abs(delta) < 1.0:
    print("  EFFECTIVELY NO DIFFERENCE. The spread is low, so this is a real reading rather")
    print("  than noise: these two settings render the same. A FREETYPE_PROPERTIES string")
    print("  that FreeType parsed and discarded looks exactly like this -- silent, no error.")
else:
    print("  Glyph ink only, so this is comparable between runs of this tool. It is NOT")
    print("  comparable to the whole-window figures in older versions of the record, which")
    print("  included the background and therefore moved with window size.")
PY

  printf '\nclosing the pair\n'
}

# The curve verbs hold stem darkening ON on both sides and vary only the control points, so
# the question they answer is narrow: does swapping one curve for another change anything,
# and in which direction.
use_curve_pair() {
  local l="${1:-stock}" r="${2:-middle}"
  CURVE_L="$(resolve_curve "$l")"
  CURVE_R="$(resolve_curve "$r")"
  LEFT_PROPS="$(props_for "$CURVE_L")"
  RIGHT_PROPS="$(props_for "$CURVE_R")"
  LEFT_LABEL="$(printf '%s' "$l" | tr '[:lower:]' '[:upper:]')"
  RIGHT_LABEL="$(printf '%s' "$r" | tr '[:lower:]' '[:upper:]')"
}

case "${1-open}" in
  open)
    open_pair >/dev/null
    printf 'Two windows are open: left %s, right %s.\n' "$LEFT_LABEL" "$RIGHT_LABEL"
    printf 'Read the paragraph in both. Press enter in each to close it.\n'
    ;;
  measure) measure ;;
  curve)
    use_curve_pair "${2-}" "${3-}"
    open_pair >/dev/null
    printf 'Two windows are open.\n'
    show_curve() { case "$1" in off) printf '<darkening disabled>' ;; "") printf '<no curve set>' ;; *) printf '%s' "$1" ;; esac; }
    printf '  left  %-12s %s\n' "$LEFT_LABEL" "$(show_curve "$CURVE_L")"
    printf '  right %-12s %s\n' "$RIGHT_LABEL" "$(show_curve "$CURVE_R")"
    ;;
  curve-measure)
    use_curve_pair "${2-}" "${3-}"
    measure
    ;;
  close)   close_all ;;
  *)       die "unknown verb '${1}'; use open, measure, curve, curve-measure or close" ;;
esac
