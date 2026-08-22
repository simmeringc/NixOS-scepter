#!/usr/bin/env bash
# Walk the capture slider and print what each position actually does in hardware.
#
# Usage: mic-gain-sweep.sh [slider values...]
#
# This is the measurement that explains the whole gain story: PipeWire's ACP
# merges the codec's Capture and Mic Boost elements into one slider, so a
# position means nothing until you read the mixer back. It also shows ACP
# pinning the converter at maximum until the slider drops below roughly 0.30.
#
# Restores the starting volume on exit, including on interrupt.
set -euo pipefail

VALUES=("$@")
[ ${#VALUES[@]} -gt 0 ] || VALUES=(1.00 0.75 0.55 0.35 0.25 0.20 0.15 0.05)

CARD=${CARD:-2}
command -v amixer >/dev/null || { echo "needs alsa-utils: nix shell nixpkgs#alsa-utils"; exit 1; }

ID=$(pw-dump | python3 -c '
import json, sys
for o in json.load(sys.stdin):
    p = (o.get("info") or {}).get("props", {})
    if p.get("media.class") == "Audio/Source" and p.get("device.id"):
        print(o["id"]); break
')
[ -n "$ID" ] || { echo "no hardware Audio/Source found"; exit 1; }

START=$(wpctl get-volume "$ID" | awk '{print $2}')
restore() { wpctl set-volume "$ID" "$START"; echo "restored slider to $START"; }
trap restore EXIT INT TERM

val() { amixer -c "$CARD" sget "$1" 2>/dev/null | grep -m1 -oE '\[-?[0-9.]+dB\]'; }

printf '%-10s %-12s %-12s\n' slider ADC-Capture Mic-Boost
for v in "${VALUES[@]}"; do
  wpctl set-volume "$ID" "$v"
  sleep 0.5
  printf '%-10s %-12s %-12s\n' "$v" "$(val Capture)" "$(val 'Rear Mic Boost')"
done
