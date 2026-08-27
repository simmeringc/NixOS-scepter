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
#   stem-darkening-ab.sh            open the pair, 50/50, and hold until you close them
#   stem-darkening-ab.sh measure    open the pair, diff the two captures, report, close
#   stem-darkening-ab.sh close      close any A/B windows left behind
#
# Neither window changes the session. Whatever the host has set stays set, and closing
# them leaves nothing behind.

set -euo pipefail

OFF_CLASS="com.typography.stemoff"
ON_CLASS="com.typography.stemon"
OFF_PROPS="autofitter:no-stem-darkening=1 cff:no-stem-darkening=1 type1:no-stem-darkening=1 t1cid:no-stem-darkening=1"
ON_PROPS="autofitter:no-stem-darkening=0 cff:no-stem-darkening=0 type1:no-stem-darkening=0 t1cid:no-stem-darkening=0"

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
    --title="STEM DARKENING: $label" \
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
  for class in "$OFF_CLASS" "$ON_CLASS"; do
    while id="$(niri msg --json windows | jq -r --arg c "$class" 'map(select(.app_id==$c))|.[0].id // empty')"; [ -n "$id" ]; do
      niri msg action close-window --id "$id" >/dev/null 2>&1 || break
      n=$((n + 1)); sleep 0.2
    done
  done
  printf 'closed %d A/B window(s)\n' "$n"
}

open_pair() {
  write_sample
  spawn "$OFF_CLASS" OFF "$OFF_PROPS" "$@"
  local off_id; off_id="$(await_window "$OFF_CLASS")" || die "the OFF window never appeared"
  spawn "$ON_CLASS" ON "$ON_PROPS" "$@"
  local on_id; on_id="$(await_window "$ON_CLASS")" || die "the ON window never appeared"
  sleep 1
  even_split "$off_id" "$on_id"
  printf '%s %s\n' "$off_id" "$on_id"
}

# Capture both windows and diff them. Backgrounds are identical bytes when the two windows
# are the same size and the background image is off, so whatever differs is glyph coverage.
measure() {
  command -v grim >/dev/null || die "grim is not on PATH; needed for measure"
  local ids off_id on_id
  ids="$(open_pair --background-image= --window-padding-x=12 --window-padding-y=12)"
  off_id="${ids% *}"; on_id="${ids#* }"
  sleep 2

  local shots; shots="$(mktemp -d)"
  local pair class label geom
  for pair in "$OFF_CLASS:OFF" "$ON_CLASS:ON"; do
    class="${pair%:*}"; label="${pair#*:}"
    geom="$(win_geom "$class")" || die "the $label window vanished before it could be captured"
    grim -t ppm -g "$geom" "$shots/$label.ppm" \
      || die "grim could not capture the $label window at $geom"
  done

  python3 - "$shots/OFF.ppm" "$shots/ON.ppm" <<'PY'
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

print(f"  region          {w1}x{h1}, {n} px")
print(f"  mean luma       OFF {sum_a / n:7.3f}   ON {sum_b / n:7.3f}")
print(f"  ink above floor OFF {ink_a:9d}   ON {ink_b:9d}")
if ink_a:
    print(f"  ink delta       {100 * (ink_b - ink_a) / ink_a:+.2f}%")
print(f"  pixels changed  {changed} ({100 * changed / n:.2f}% of the region)")
print()
if changed < n // 500:
    print("  Below the noise floor. The two windows rendered the same: check that the ON")
    print("  window really carried FREETYPE_PROPERTIES, and that nothing re-used a process.")
else:
    print("  Item 6 measured +19.4% for JetBrainsMono in isolation. A whole window of text")
    print("  is mostly background, so the window-wide figure is much smaller (+2.9% was the")
    print("  original Ghostty measurement). Compare against those, not against zero.")
PY

  rm -rf "${shots:?}"
  printf '\nclosing the pair\n'
  niri msg action close-window --id "$off_id" >/dev/null 2>&1 || true
  niri msg action close-window --id "$on_id" >/dev/null 2>&1 || true
}

case "${1-open}" in
  open)
    open_pair >/dev/null
    printf 'Two windows are open: left OFF, right ON.\n'
    printf 'Read the paragraph in both. Press enter in each to close it.\n'
    ;;
  measure) measure ;;
  close)   close_all ;;
  *)       die "unknown verb '${1}'; use open, measure or close" ;;
esac
