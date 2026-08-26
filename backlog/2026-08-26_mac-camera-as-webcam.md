# 2026-08-26_mac-camera-as-webcam.md: borrowing the client's camera

_Captured 2026-08-26. Status: **candidate work, not scheduled. Nothing built on either
machine.** Occasion: wanting a Photo Booth-style mirror on this desktop and discovering it has
no camera at all. Subject: making the MacBook's camera an ordinary `/dev/video*` device here._

## The gap

**This machine has no camera.** Checked rather than assumed: no `/dev/video*` node, no
`uvcvideo` or `videodev` in `/proc/modules`, and the USB tree holds only the keyboard, the
mouse, the T7, the i1Display3 and the MSI light controller. Nothing to plug into, either: the
desktop lives under a desk and the machine that is actually in front of a face is the MacBook
driving it through Moonlight. That machine has a camera the desktop cannot see.

## Why the stream cannot carry it

The same wall as the client microphone, and further from moving. Sunshine and Moonlight carry
media in one direction, host to client. Checked in the running `sunshine-2026.516.143833`:
"camera" and "webcam" occur **zero** times in the binary, and the single `webcam` string
anywhere in the package is `amd_usage_webcam`, an AMF encoder tuning preset that has nothing to
do with capture. The microphone at least has three community forks that implement it; a client
camera channel is not implemented, forked or proposed by anyone.

So the camera travels beside the session or not at all.
`subsystems/remote-desktop/2026-08-25_client-microphone.md` holds the reasoning for that shape,
the tailnet path it uses and the decisions behind it. This item does not restate them.

## The shape it would take

```
Mac camera ──ffmpeg videotoolbox──► RTP/H.264 ──tailnet──► ffmpeg ──► /dev/videoN (v4l2loopback)
             avfoundation            UDP 46999             receiver    "Remote Camera (MacBook)"
```

**The one structural difference from the mic is what it costs on this end.** PipeWire receives
RTP audio itself, so `mic-remote.nix` is a config block and no process. Nothing does that for
video: there is no module that turns an RTP stream into a V4L2 device, so this needs a kernel
module (`v4l2loopback`, packaged at 0.15.3 for the 6.18 kernel this machine runs) plus a
long-lived ffmpeg that decodes into it. Two moving parts where the mic has none.

What it buys is that the result is an ordinary camera. Anything enumerating `/dev/video*` sees
it and cannot tell it is not local, and `exclusive_caps=1` is the option that makes Chromium
accept it rather than skip it.

## What to settle when it is picked up

1. **Codec, and whether an SDP file is used.** Uncompressed is off the table here: the mic
   could afford L16 at 768 kbit/s, but 1080p30 raw is over a gigabit. H.264 through
   `h264_videotoolbox` costs the Mac almost nothing. Writing an `.sdp` on the receiver removes
   the format-guessing landmine the mic path lives with, where a mismatch decodes as garbage
   instead of erroring.
2. **Whether the device should exist while nothing is sending.** The mic's answer was a session
   priority too low to ever be autoconnected. V4L2 has no equivalent: a loopback device is
   present or absent, and a present one with no producer is a camera that hands out nothing to
   whatever picks the first camera in the list. Either the module loads on demand with the
   sender, or this is accepted and named clearly enough that a human does not pick it by
   accident.
3. **Receiver by hand or as a user service.** The mic's sender is manual by decision, because it
   holds the Mac's input open. The receiver on this side is cheap and idle, which argues for a
   service, but a service that respawns a dead ffmpeg forever is its own noise.
4. **Resolution and framerate are a contract**, the same way the mic's rate and format are. The
   sender and the module move together or the picture is wrong.
5. **Port 46999**, free beside the mic's 46998 and clear of Sunshine's 47984-48010. No
   `allowedUDPPorts` entry, for the reason the mic states: `tailscale0` is the only trusted
   interface and that is the entire access control.

## What the Mac owes

`brew install ffmpeg`, a sender script kept beside the mic's, and the camera permission grant.
ffmpeg is not installed there yet and the mic sender is owed for the same reason: both are
waiting on the client being rebuilt. The camera permission fails the way
the microphone one does: denied, ffmpeg opens the device and streams black frames, and nothing
on either machine reports a problem.

## Not covered

- **Latency is unmeasured and will be worse than the mic's**, which is itself unmeasured;
  encode and decode sit on top of the 1 ms tailnet path. Adequate for a mirror is not the same
  as adequate for a call, and nothing here establishes either.
- **Whether GNOME Snapshot accepts a loopback device is unverified.** It enumerates through
  PipeWire rather than opening `/dev/video*` directly, so PipeWire's V4L2 monitor has to pick
  the device up first. `ffplay` on the raw stream needs none of this and is the fallback if the
  loopback path disappoints.
- **Picture quality is not judged.** It is a FaceTime camera through an H.264 round trip.
- **The Mac's own Photo Booth is still the right answer for simply looking at yourself.** This
  is only worth building to hand the camera to applications running *here*.
