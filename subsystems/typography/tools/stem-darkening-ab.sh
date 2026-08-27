#!/usr/bin/env bash
# Side-by-side A/B for FreeType stem darkening, without a rebuild or a relogin.
#
# There is no button that turns this on and off, and there cannot be one. FreeType reads
# FREETYPE_PROPERTIES once at library init, so a running process keeps whatever it started
# with. Two processes launched at the same moment with different values is the only honest
# comparison, and that is what this does.
#
# It only opens terminals because Ghostty is the only surface on this machine that honours
# the setting. Chromium (Brave, Obsidian) and Qt Quick (the bar, every shell app) set the
# FreeType properties programmatically at init and ignore the environment. Measured in
# subsystems/typography/2026-08-15_font-improvements.md, item 6.
#
# The two windows carry Ghostty's real config, so what you are judging is your terminal
# rather than a mockup. `measure` is the exception: it strips the background image and pins
# the padding, because a photo behind the glyphs makes the pixel diff meaningless.
#
#   stem-darkening-ab.sh                 darkening off vs on, 50/50, held open
#   stem-darkening-ab.sh measure         the same pair, captured and diffed, then closed
#   stem-darkening-ab.sh curve [A] [B]           darkening ON in both, two curves compared
#   stem-darkening-ab.sh curve-measure [A] [B]   the same, captured and diffed
#
# A and B are `default`, `middle`, `lucidglyph`, or eight raw numbers; they default to
# default and lucidglyph. `curve default middle` is the useful one once lucidglyph reads too
# heavy.
#   stem-darkening-ab.sh close           close any A/B windows left behind
#
# Neither window changes the session. Whatever the host has set stays set, and closing
# them leaves nothing behind.

set -euo pipefail

LEFT_CLASS="com.typography.stemoff"
RIGHT_CLASS="com.typography.stemon"

DARK_OFF="autofitter:no-stem-darkening=1 cff:no-stem-darkening=1 type1:no-stem-darkening=1 t1cid:no-stem-darkening=1"
DARK_ON="autofitter:no-stem-darkening=0 cff:no-stem-darkening=0 type1:no-stem-darkening=0 t1cid:no-stem-darkening=0"

# The curve is a piecewise-linear map from stem width to how much to thicken it, four
# (width, amount) points, both axes in 1000ths of a pixel. FreeType's default barely touches
# medium stems; lucidglyph's roughly doubles the peak and holds it across a much wider band,
# while removing darkening from hairline stems entirely and handing those to a separate
# fontconfig embolden rule below 14px.
#
# FreeType documents a constraint lucidglyph's curve BREAKS: y values "must be monotonically
# decreasing". Theirs goes 0 -> 500, which rises. Whether FreeType clamps it, rejects the
# whole string, or honours it anyway is not answerable from the documentation, which is why
# `curve` measures it instead of trusting it. A rejected property is silent.
# At the size Ghostty actually draws (11pt at scale 1.5, about 16.5px) JetBrainsMono's stems
# land around x=1200-1600, so the only part of these curves that matters day to day is the
# height of the plateau there: 275 default, 500 lucidglyph. That is nearly double, which is
# why lucidglyph reads bold rather than merely darker.
#
# middle sits at 375 and keeps the default's hairline darkening instead of zeroing it, so
# small text does not thin out the way it does under lucidglyph's curve without lucidglyph's
# companion embolden rule. Its y values also decrease monotonically, which is what FreeType
# documents and lucidglyph's curve breaks.
CURVE_DEFAULT="500,400,1000,275,1667,275,2333,0"
CURVE_MIDDLE="500,400,1000,375,2000,375,3000,0"
CURVE_LUCIDGLYPH="500,0,1000,500,2500,500,4000,0"

resolve_curve() {
  case "$1" in
    default)    printf '%s' "$CURVE_DEFAULT" ;;
    middle)     printf '%s' "$CURVE_MIDDLE" ;;
    lucidglyph) printf '%s' "$CURVE_LUCIDGLYPH" ;;
    *,*)        printf '%s' "$1" ;;
    *)          die "unknown curve '$1'; use default, middle, lucidglyph, or eight numbers" ;;
  esac
}

LEFT_PROPS="$DARK_OFF"
RIGHT_PROPS="$DARK_ON"
LEFT_LABEL="OFF"
RIGHT_LABEL="ON"

die() { printf 'stem-darkening-ab: %s\n' "$*" >&2; exit 1; }

command -v ghostty  >/dev/null || die "ghostty is not on PATH"
command -v niri     >/dev/null || die "niri is not on PATH; this tool tiles through niri IPC"
command -v jq       >/dev/null || die "jq is not on PATH"
niri msg version >/dev/null 2>&1 || die "no niri compositor is answering IPC"

SAMPLE=""
cleanup() { [ -n "$SAMPLE" ] && rm -rf "${SAMPLE:?}"; }
trap cleanup EXIT

# The sample is the same bytes in both windows. It leads with prose at reading length,
# because that is where a weight change is felt rather than spotted, and ends with the
# cases that break first: small digits, punctuation runs, and dense symbol lines.
write_sample() {
  SAMPLE="$(mktemp -d)"
  cat >"$SAMPLE/text" <<'SAMPLE_EOF'

  STEM DARKENING: %LABEL%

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
  local body="$SAMPLE/$label"
  sed "s/%LABEL%/$label/" "$SAMPLE/text" >"$body"
  FREETYPE_PROPERTIES="$props" setsid ghostty \
    --gtk-single-instance=false \
    --class="$class" \
    --title="$label" \
    "$@" \
    -e sh -c "cat '$body'; printf '  [enter closes this window]  '; read -r _" \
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

close_all() {
  local class id n=0
  for class in "$LEFT_CLASS" "$RIGHT_CLASS"; do
    while id="$(niri msg --json windows | jq -r --arg c "$class" 'map(select(.app_id==$c))|.[0].id // empty')"; [ -n "$id" ]; do
      niri msg action close-window --id "$id" >/dev/null 2>&1 || break
      n=$((n + 1)); sleep 0.2
    done
  done
  printf 'closed %d A/B window(s)\n' "$n"
}

open_pair() {
  write_sample
  spawn "$LEFT_CLASS" "$LEFT_LABEL" "$LEFT_PROPS" "$@"
  local l_id; l_id="$(await_window "$LEFT_CLASS")" || die "the $LEFT_LABEL window never appeared"
  spawn "$RIGHT_CLASS" "$RIGHT_LABEL" "$RIGHT_PROPS" "$@"
  local r_id; r_id="$(await_window "$RIGHT_CLASS")" || die "the $RIGHT_LABEL window never appeared"
  sleep 1
  even_split "$l_id" "$r_id"
  printf '%s %s\n' "$l_id" "$r_id"
}

# Capture both windows and diff them. Backgrounds are identical bytes when the two windows
# are the same size and the background image is off, so whatever differs is glyph coverage.
measure() {
  command -v grim >/dev/null || die "grim is not on PATH; needed for measure"
  local ids l_id r_id
  ids="$(open_pair --background-image= --window-padding-x=12 --window-padding-y=12)"
  l_id="${ids% *}"; r_id="${ids#* }"
  sleep 2

  # niri's lanes scroll, so a window's position is only meaningful once it is in view -- a
  # column parked off the left edge reports a negative x and grim refuses it. Focusing each
  # window scrolls it back in before its geometry is read. Both are captured while focused,
  # so whatever focus does to a window is done to both and cancels in the diff.
  local shots; shots="$(mktemp -d)"
  local pair class id label geom
  for pair in "$LEFT_CLASS:left:$l_id" "$RIGHT_CLASS:right:$r_id"; do
    class="${pair%%:*}"; label="$(printf '%s' "$pair" | cut -d: -f2)"; id="${pair##*:}"
    niri msg action focus-window --id "$id" >/dev/null 2>&1 || true
    sleep 0.6
    geom="$(win_geom "$class")" || die "the $label window vanished before it could be captured"
    case "$geom" in
      -*) die "the $label window is still off screen at $geom; close some columns and re-run" ;;
    esac
    grim -t ppm -g "$geom" "$shots/$label.ppm" \
      || die "grim could not capture the $label window at $geom"
  done

  python3 - "$shots/left.ppm" "$shots/right.ppm" "$LEFT_LABEL" "$RIGHT_LABEL" <<'PY'
import sys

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

w1, h1, a = read_ppm(sys.argv[1])
w2, h2, b = read_ppm(sys.argv[2])
if (w1, h1) != (w2, h2):
    print(f"windows are different sizes ({w1}x{h1} vs {w2}x{h2}); resize and re-run")
    sys.exit(1)

# Rec. 709 luma, integer weights. Ink is light-on-dark here, so more ink is more luma.
def luma(buf):
    return [(54 * buf[i] + 183 * buf[i + 1] + 19 * buf[i + 2]) >> 8 for i in range(0, len(buf), 3)]

la, lb = luma(a), luma(b)
n = len(la)
sum_a, sum_b = sum(la), sum(lb)
floor_ = min(min(la), min(lb))
ink_a = sum(v - floor_ for v in la)
ink_b = sum(v - floor_ for v in lb)
changed = sum(1 for i in range(n) if abs(la[i] - lb[i]) > 3)

left_name, right_name = sys.argv[3], sys.argv[4]
print(f"  region          {w1}x{h1}, {n} px")
print(f"  mean luma       {left_name} {sum_a / n:.3f}   {right_name} {sum_b / n:.3f}")
print(f"  ink above floor {left_name} {ink_a}   {right_name} {ink_b}")
if ink_a:
    print(f"  ink delta       {100 * (ink_b - ink_a) / ink_a:+.2f}%  ({left_name} -> {right_name})")
print(f"  pixels changed  {changed} ({100 * changed / n:.2f}% of the region)")
print()
if changed < n // 500:
    print("  BELOW THE NOISE FLOOR: the two windows rendered the same.")
    print("  Either the property never reached the process, or FreeType parsed the string")
    print("  and discarded it. A rejected FREETYPE_PROPERTIES is silent -- there is no")
    print("  warning and no error, so identical output is the only symptom you get.")
else:
    print("  Item 6 measured +19.4% for JetBrainsMono in isolation, and +2.9% across a whole")
    print("  Ghostty window, which is mostly background. Compare against those, not zero.")
PY

  rm -rf "${shots:?}"
  printf '\nclosing the pair\n'
  niri msg action close-window --id "$l_id" >/dev/null 2>&1 || true
  niri msg action close-window --id "$r_id" >/dev/null 2>&1 || true
}

# The curve verb holds stem darkening ON on both sides and varies only the curve, so the
# question it answers is narrow: does swapping FreeType's default control points for
# lucidglyph's change anything at all, and if so, in which direction.
use_curve_pair() {
  local l="${1:-default}" r="${2:-lucidglyph}"
  local lv rv
  lv="$(resolve_curve "$l")" || exit 1
  rv="$(resolve_curve "$r")" || exit 1
  LEFT_PROPS="$DARK_ON autofitter:darkening-parameters=$lv"
  RIGHT_PROPS="$DARK_ON autofitter:darkening-parameters=$rv"
  LEFT_LABEL="CURVE: $(printf '%s' "$l" | tr '[:lower:]' '[:upper:]')"
  RIGHT_LABEL="CURVE: $(printf '%s' "$r" | tr '[:lower:]' '[:upper:]')"
  CURVE_L="$lv"; CURVE_R="$rv"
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
    printf 'Two windows are open, stem darkening ON in both.\n'
    printf '  left  %-24s %s\n' "$LEFT_LABEL" "$CURVE_L"
    printf '  right %-24s %s\n' "$RIGHT_LABEL" "$CURVE_R"
    ;;
  curve-measure)
    use_curve_pair "${2-}" "${3-}"
    measure
    ;;
  close)   close_all ;;
  *)       die "unknown verb '${1}'; use open, measure, curve, curve-measure or close" ;;
esac
