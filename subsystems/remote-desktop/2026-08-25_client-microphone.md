# 2026-08-25_client-microphone.md: hearing the client, not just showing it the screen

_Snapshot: 2026-08-25. Status: **the receive path is built and verified in isolation on this
host; the client half is DEFERRED and this document is a TODO until it lands.** The MacBook is
due to be wiped, so installing ffmpeg and the sender on the machine as it stands would be work
thrown away. Nothing on this host waits on that - the module is committed and takes effect at
the next rebuild. What is owed, on the rebuilt Mac: ffmpeg, the sender script, the microphone
permission grant, and the first end-to-end run, which is also what turns the latency figure
below from arithmetic into measurement; those steps wait on the
client machine being rebuilt. Subject:
`modules/features/audio/mic-remote.nix`, `2026-08-25_mac-mic-send.sh` beside this file._

**Boundary with `audio/`.** That subsystem owns the local signal path: the jack, its gain, the
denoise chain, what the numbers along it are and why. This one owns getting a microphone
across the network in the first place. The source this creates lands in that subsystem's
inventory, and everything about how it *sounds* is judged there.

## Why the stream cannot carry it

The problem stated plainly: the desktop is driven from the MacBook, so the microphone worth
talking into is the one on the MacBook, and the desktop can only see microphones plugged into
the desktop.

The Sunshine/Moonlight protocol has no channel for it. Audio runs one direction, host to
client, and there is nothing to configure because there is nothing there. Checked rather than
assumed: in the running `sunshine-2026.516.143833`, the single occurrence of "microphone"
anywhere in the package is help text for `audio_sink` explaining that a **macOS host** can
only capture microphones. Nothing addresses a client's. Upstream tracks the feature as
planned with a 6-months-or-more estimate.

Three community forks do implement it, and all three land in the same place: a patched
`moonlight-qt` client sends Opus frames over the existing encrypted control tunnel, and the
Apollo host fork injects them into **Steam Streaming Microphone**, a Windows virtual audio
driver. The host requirement is Windows 10 or 11. The macOS *client* builds exist and are
irrelevant, because the host here is Linux and the piece that would receive the audio does
not exist for it.

So the mic travels beside the session or not at all.

## What was built

```
MacBook mic ──ffmpeg──► RTP/L16 ──tailnet──► module-rtp-source ──► remote_mic (Audio/Source)
              avfoundation        UDP 46998    100.64.0.1         priority.session 1000
```

One process on the Mac, run by hand when the mic is wanted, and one PipeWire module on the
host that is always loaded and idle until packets arrive. No daemon was written and no helper
process runs on this host: `libpipewire-module-rtp-source` ships with the PipeWire already
installed and produces a first-class source node, so applications see it in the same device
list as the analog mic, with no shim in between.

The tailnet is what makes this cheap. Both machines already hold a direct WireGuard path to
each other, and while they sit on one LAN that path measures 1 ms
(`pong from 174-macbook-pro-2024 (100.64.0.4) via 10.0.0.2:41641 in 1ms`). The audio never
leaves the house and is encrypted regardless of where it goes.

_Amended 2026-09-03:_ the address in the diagram is the pre-reinstall node's. The root
reinstall that day minted a new node, now `100.64.0.2`, so the sender's default was changed
from the address to the MagicDNS name `nixos-scepter.tail-example.ts.net` (`nixos.tail-example.ts.net` until the
2026-09-16 rename), which follows the machine
through reinstalls. The tailnet itself is `subsystems/network/2026-09-03_tailnet-and-tailcat.md`.

## How to run it

On the Mac, once: `brew install ffmpeg`, copy `2026-08-25_mac-mic-send.sh` over, and run it.
macOS raises a microphone permission prompt against the terminal on first launch; grant it.

On the host, nothing. The receiver is declarative and already listening. Pick
**Remote Mic (Moonlight client)** in whatever application wants it. To hand it to something
that offers no device choice, read its node id out of `wpctl status` and make it the default
for the session with `wpctl set-default <id>`, then put the default back to `rnnoise_source`
afterward - WirePlumber writes that choice to `default-nodes` and it outranks the priorities
in D4 until it is changed back.

Verifying it works, in the order that isolates the fault fastest:

| check | command | means |
| --- | --- | --- |
| receiver loaded | `wpctl status \| grep remote_mic` | the module took; a miss means read `journalctl --user -u pipewire` |
| packets arriving | `pw-top`, watch the node leave idle | the tailnet path and the port are right |
| audio is real | `pw-record --target=remote_mic /tmp/x.wav` then look at the level | the format agrees end to end |

## Decisions

- **D1 - a stream beside the session, not a fork of the stack.** Apollo plus a patched client
  is the only thing that puts the mic *inside* the Moonlight session, and its receive half is
  Windows-only, so it cannot be adopted here at any price. Even if it could, it would mean
  replacing a Sunshine whose output, adapter, capture backend and prep commands are all tuned
  to this hardware (`2026-08-17_sunshine-design.md`) for one feature.
- **D2 - PipeWire receives it directly; no bridge process on the host.** The alternative was
  ffmpeg decoding on this end into a null sink and a loopback, which is three moving parts
  and a virtual device that lies about what it is. `module-rtp-source` is one config block and
  the result is an honest `Audio/Source`.
- **D3 - uncompressed L16, not Opus.** Opus would cost a twentieth of the bandwidth. It was
  not taken because neither end ever sees the other's SDP: with no session description
  exchanged, the payload type and format have to be agreed by hand at both ends, and a
  disagreement decodes as noise rather than as an error. 768 kbit/s beside a video stream
  already running at 83.8 Mbit/s is not worth that. Revisit only if the Mac ever streams from
  somewhere the uplink is thin.
- **D4 - it can never become the default microphone.** `priority.session = 1000` sits below
  the analog source's 2009 and far below `rnnoise_source`'s 3000. A source that is silent
  whenever a process on another machine is not running must be chosen deliberately; inheriting
  it by autoconnect would present as "my mic stopped working" on the day the sender was not
  started.
- **D5 - no firewall port is opened, and none should be.** `tailscale0` is a trusted interface
  (`modules/features/network/tailscale.nix`), so the socket answers tailnet peers and is
  unreachable from the LAN or the internet. An `allowedUDPPorts` entry would make the mic
  receivable by anything on the local network, which is the one change that turns this from
  private to not.
- **D6 - `nofail` on the module.** A `context.modules` entry is mandatory: a failure to
  initialise takes `pipewire.service` with it and the machine loses all audio, which is how
  the rnnoise LADSPA plugin failed before its rpath was patched. This module binds a socket
  and so can fail for reasons no config controls. The flag makes that failure cost the remote
  mic and nothing else.
- **D7 - the sender is run by hand, not by a launch agent.** It holds the Mac's input open for
  as long as it lives, lighting the recording indicator and drawing battery. A mic that is
  live only when asked for is the correct default on a laptop; a launch agent can be added
  later if starting it ever becomes the friction.

## Evidence

The receive path was proven on this host alone, with the sender simulated locally, so that
nothing depended on the Mac and so that the running Moonlight session's audio was never
interrupted. The module was loaded as an ordinary client with `pw-cli -m load-module` rather
than into the daemon config, which meant no `pipewire` restart and a node that vanished when
the test process was killed.

A 440 Hz sine sent to `127.0.0.1:46998` as `pcm_s16be`, recorded back off the resulting node:

| measure | value |
| --- | --- |
| recording | 4.98 s, 768 kb/s, unbroken |
| full band | mean -21.5 dBFS, peak -17.0 dBFS |
| above 1.5 kHz | mean -40.8 dBFS |

The third row is the one that matters and is the reason a tone was used rather than noise.
**A byte-order or format disagreement decodes as broadband hash, not as silence or an error**,
so "audio arrived" proves nothing on its own. A clean 440 Hz tone puts essentially no energy
above 1.5 kHz, and the 19.3 dB gap between that band and the full-band mean is what says the
receiver's `S16BE / 48000 / 1ch` matches what the sender emitted. The residual in that band is
the recording's own start and stop transients.

The host was returned to its prior state afterward: the test node is gone and the source list
is the single analog input it was before.

## Landmines

- **A format mismatch does not announce itself.** Nothing negotiates across this link. Change
  the codec, rate or channel count in the sender and the receiver keeps decoding whatever
  arrives against its configured format, producing noise that sounds like a hardware fault.
  The two files hold one contract: `mic-remote.nix` and `2026-08-25_mac-mic-send.sh` move
  together, port included.
- **A denied macOS microphone permission sends perfect silence.** ffmpeg opens the device,
  streams, and reports nothing wrong. `remote_mic` will exist on the host, leave idle, and
  carry nothing. Suspect this first, before anything on the Linux side.
- **The desktop's denoise chain does not touch this source.** `rnnoise_source` wraps the
  analog jack (`audio/2026-08-21_audio-input-output.md`); the remote source arrives raw, as
  whatever the Mac's own input processing produced. They are not comparable inputs and should
  not be assumed to sound alike.
- **Echo is the obvious untested failure.** If the Moonlight session is playing the desktop's
  audio through the Mac's speakers while the Mac's mic is open, that audio goes back to the
  desktop. Use headphones on the Mac until this is characterised.

## Not covered

- **End-to-end latency is unmeasured.** The receiver holds 60 ms by configuration and the
  tailnet path measures 1 ms on-LAN; what ffmpeg's capture and packetisation add on the Mac
  was not measured, and the total was never checked against a clap test.
- **Only the on-LAN path has been reasoned about.** Off the LAN the two machines still connect
  directly through hole punching, but if that ever falls back to a relay the added hop lands
  entirely on this stream's latency budget, and 60 ms of buffer may not be enough.
- **Nothing starts the sender automatically**, by decision (D7). Starting the mic is a manual
  step on the Mac every session.
- **No echo cancellation and no denoise on this path.** Neither was attempted.
  `module-echo-cancel` exists and would be the place to start if the echo above turns out to
  bite; RNNoise on this source would be a second filter-chain, and the existing one's warning
  about a second chain autoconnecting onto the default source applies.
