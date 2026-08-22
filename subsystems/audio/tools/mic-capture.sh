#!/usr/bin/env bash
# Record the raw mic and the processed source at once, so both see the same input.
#
# Usage: mic-capture.sh <seconds> <output-dir> [raw-node] [processed-node]
#
# Recording both together is what makes the two comparable at all; recorded one
# after the other, the room has moved on and the difference is the room.
#
# Float format on purpose: the processed path drops below the 16-bit noise floor
# when nothing is being said, and in 16-bit that reads as literal digital zero.
set -euo pipefail

SECS=${1:?usage: mic-capture.sh <seconds> <output-dir> [raw-node] [processed-node]}
OUT=${2:?usage: mic-capture.sh <seconds> <output-dir> [raw-node] [processed-node]}
RAW=${3:-alsa_input.pci-0000_10_00.6.analog-stereo}
PRO=${4:-rnnoise_source}

mkdir -p "$OUT"
rm -f "$OUT/raw.wav" "$OUT/processed.wav"

echo ">>> TALK NORMALLY NOW for ${SECS}s  (silence instead, for a noise floor) <<<"
# --volume=1.0 so the recorder's own stream volume cannot scale the reading.
timeout -s INT "$SECS" pw-record --target="$RAW" --rate=48000 --channels=1 \
  --format=f32 --volume=1.0 "$OUT/raw.wav" >/dev/null 2>&1 &
timeout -s INT "$SECS" pw-record --target="$PRO" --rate=48000 --channels=1 \
  --format=f32 --volume=1.0 "$OUT/processed.wav" >/dev/null 2>&1 &
wait
echo ">>> done: $OUT/raw.wav, $OUT/processed.wav"
