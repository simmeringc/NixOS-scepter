#!/bin/sh
# Runs on the MacBook, NOT on this host. Captures the Mac's built-in microphone and streams
# it to the nixos desktop over the tailnet, where modules/features/audio/mic-remote.nix
# receives it and publishes it as the PipeWire source "remote_mic".
#
# Copy it to the Mac (it is kept here so it survives a reinstall of either machine):
#   scp ~/nixos/subsystems/remote-desktop/2026-08-25_mac-mic-send.sh mac:~/bin/mac-mic
#
# Needs ffmpeg on the Mac: `brew install ffmpeg`.
#
# The first run raises macOS's microphone permission prompt against whichever terminal
# launches it. Grant it. Denied, ffmpeg still opens the device and still sends packets, but
# every sample is silence and nothing anywhere reports an error - that is the failure mode
# to suspect first when remote_mic exists on the desktop and carries nothing.
#
# To find the device index for MIC_DEVICE, which is rarely anything but 0:
#   ffmpeg -f avfoundation -list_devices true -i ""
#
# Run it only while the mic is wanted. It holds the input open for as long as it lives, which
# keeps the orange recording dot lit in the menu bar and costs battery. Ctrl-C ends it.
set -eu

HOST="${MIC_HOST:-nixos-scepter.tail-example.ts.net}"   # MagicDNS name: the 100.x address changes per reinstall
PORT="${MIC_PORT:-46998}"           # must match source.port in mic-remote.nix
DEVICE="${MIC_DEVICE:-:0}"          # ":N" is avfoundation for "no video, audio device N"

# pcm_s16be mono at 48 kHz is RTP's L16, which is what the receiver is configured to decode.
# Changing the codec, rate or channel count here means changing mic-remote.nix to match:
# nothing negotiates, so a mismatch decodes as noise rather than as an error.
exec ffmpeg -hide_banner -loglevel warning \
  -fflags nobuffer \
  -f avfoundation -i "$DEVICE" \
  -ac 1 -ar 48000 -c:a pcm_s16be \
  -f rtp "rtp://$HOST:$PORT"
