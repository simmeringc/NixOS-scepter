# 2026-08-21_audio-input-output.md: what this machine hears, and what it plays

_Snapshot: 2026-08-21, amended 2026-08-23, 2026-08-25 and 2026-09-04. Status: **the capture chain is
rebuilt, measured and live**; the playback path is still uncharacterised, but no longer
unmanaged - it comes up at a declared 50% every session (D7) and the 5080's HDMI sink is
pinned to the TV's pin (D9). This machine now has a **second
microphone that is not attached to it** (D8), unmeasured, deliberately never the default, and
with nothing sending to it yet: the client half is deferred until the client
machine is rebuilt.
Two commits built the capture chain: `ebbf98e` made the filtered source the default
microphone, `4027365` re-split its gain to keep converter headroom. Subject:
`modules/features/audio/mic-gain.nix`, `modules/features/audio/mic-denoise.nix`,
`modules/features/audio/mic-remote.nix`, `modules/features/audio/pipewire.nix`,
`modules/features/audio/hdmi-tv-sink.nix` (D9)._

**Boundary with `device-management/`.** That subsystem owns the Device Manager application,
the face over PipeWire and BlueZ that a person clicks. This one owns the signal path itself:
what the samples pass through between the jack and an application, and why the numbers along
it are the numbers they are. When the two disagree about a control, the mixer is the truth
and both records are wrong.

## The hardware, because every number below is relative to it

| | |
| --- | --- |
| Codec | Realtek ALC897 on MSI PRO B850-P WIFI |
| Card | `alsa_card.pci-0000_10_00.6`, ACP profile `output:analog-stereo+input:analog-stereo` |
| Mic in | gaming headset boom mic, rear jack, ACP route `analog-input-rear-mic`, pin `0x18` |
| Phones out | same headset, rear jack the codec reports as Line Out |
| ADC | node `0x08`, `Capture` 0-63 in 0.75 dB steps, spanning -17.25 to +30 dB |
| Mic boost | `Rear Mic Boost` 0-3 in 10 dB steps, spanning 0 to +30 dB |

The mic is mono into a stereo route. The codec duplicates it: measured left/right
correlation is +0.9997, so there is no dead channel and nothing to gain by splitting them.

## What was wrong

The mic hissed under everything. The cause was not the noise suppressor failing, and not
the mic boost alone, which is where the first guess went. **The capture path ran at about
+50 dB of analog gain.**

WirePlumber defaults a source route to volume `1.0`. PipeWire's ACP merges the codec's
`Capture` element and its `Rear Mic Boost` element into one slider, so on this path `1.0`
is +60 dB and the `0.75` the input sat at was +50 dB. Nothing was misconfigured; the stock
default is simply catastrophic on an HDA analog mic.

**ACP also fills that slider from the wrong end for noise.** Sweeping it and reading the
hardware back at each step:

| slider | ADC `Capture` | `Rear Mic Boost` | total analog | measured floor |
| --- | --- | --- | --- | --- |
| 1.00 | +30 dB | +30 dB | +60 dB | |
| 0.75 | +30 dB | +20 dB | **+50 dB** | **-47.63 dBFS** |
| 0.55 | +30 dB | +10 dB | +40 dB | -54.45 dBFS |
| 0.35 | +30 dB | 0 dB | +30 dB | -63.66 dBFS |
| 0.25 | +23.25 dB | 0 dB | +23 dB | -72.42 dBFS |
| 0.15 | +10.5 dB | 0 dB | +10 dB | -84.04 dBFS |

It pins the ADC at its +30 dB maximum for every position down to roughly 0.30 and only then
starts backing it off, so **no slider position pairs a low ADC gain with a modest boost.**
Turning the whole slider down is the only lever the merged control offers.

The floor tracks the gain very nearly 1:1 across that sweep: 40 dB of gain removed took
36.4 dB of noise with it. **That places the noise source upstream of the converter, in the
mic and preamp**, and it is the fact the whole gain split later rests on.

## The chain as built

```
rear mic ──► ADC +18.00 dB, boost 0 dB ──► capture_FL (mono)
   └─► bq_highpass 90 Hz Q 0.707 ─► rnnoise noise_suppressor_mono ─► linear Mult 3.5 ─► rnnoise_source
```

`rnnoise_source` carries `priority.session = 3000`, above the ALSA source's 2009, and is the
default microphone. Every consumer that asks for the default gets the processed signal.

## The input that is not plugged in

There is a second microphone in the device list, and it is not on this machine. When the
desktop is driven from the MacBook over Moonlight, the mic worth talking into is on the
MacBook, and the Moonlight protocol carries audio only outward. So the client sends its mic
here as a separate RTP stream over the tailnet and `module-rtp-source` publishes it as
`remote_mic`.

```
MacBook mic ──ffmpeg L16──► tailnet UDP 46998 ──► remote_mic (priority.session 1000)
```

Everything about why it is a separate stream, what it cost to establish that no protocol
channel exists, and how to run it is in `remote-desktop/2026-08-25_client-microphone.md`.
What belongs here is what it means for the signal path: **nothing in this document's chain
applies to it.** The gain staging, the high-pass, RNNoise and the makeup gain all wrap the
analog jack. `remote_mic` arrives as whatever the Mac's own input processing produced, has
been through no stage measured on this page, and shares none of the numbers below. Treat it
as an unmeasured input that happens to appear in the same list.

## Decisions

- **D1 - turn the merged slider down; do not fork ACP's mixer path.** ACP owns these
  controls and rewrites them, so `amixer` changes do not survive. The path config could be
  overridden through `ACP_PATHS_DIR` to pin the boost independently, and that was tested and
  rejected: the sweep shows the noise is upstream of both gain elements, so splitting them
  buys nothing measurable and costs a forked copy of an upstream data directory.
- **D2 - the processed source is the default; the raw source stays selectable.** The
  previous arrangement denoised only dictation while games, browsers and chat got the raw
  mic. RNNoise is speech-trained and would mangle an instrument or a room recording, which
  is the one case worth reaching for the raw source.
- **D3 - the filter's capture side is left to autoconnect, not pinned.** Making a filter
  the default source raises the obvious question of whether it then feeds itself. It does
  not: both ends share a `node.link-group`, which is exactly WirePlumber's guard against
  self-linking, and this was verified across a cold restart with the new default already
  saved. Pinning `target.object` would have hardcoded a PCI address for no gain.
- **D4 - high-pass ahead of the suppressor.** RNNoise has no useful answer for
  low-frequency rumble. This input measured 20-60 Hz sitting about 14 dB above everything
  else; one biquad takes ~25 dB off it and ~10 dB off 60-125 Hz, leaving the speech band
  alone.
- **D5 - makeup gain after the suppressor, never before.** Feeding RNNoise a hotter signal
  changes what it decides is speech. Gain after it is predictable and, because the residual
  it leaves is around -119 dBFS, costs no audible noise.
- **D6 - the gain sits 18 dB analog and 10.9 dB digital, deliberately.** At +23.25 dB analog
  the level placed speech well but a single plosive reached +0.28 dBFS and clipped. Clipping
  happens in the converter where nothing downstream can undo it. Moving 5.25 dB across the
  converter buys that headroom back for free, because D1's finding says the noise does not
  originate there.
- **D7 (2026-08-23) - the playback level is declared, not remembered.** Every sink comes up
  at 50% (`device.routes.default-sink-volume = 0.125` linear) and `device.restore-routes` is
  off, so no saved level is written to outrank it. Same reasoning as the stream props already
  disabled in `pipewire.nix`: a level a transient event left behind should not become the
  level the speakers boot at. Route *selection* falls to `find-best-routes.lua` and
  `device.restore-profile` stays on, so the card keeps its profile and jack detection still
  moves output between speakers and headphones. The cost is that a hand-set level dies with
  the session, on the outputs and on the mic alike.
- **D8 (2026-08-25) - the network mic ranks below both local sources and is never inherited.**
  `remote_mic` carries `priority.session = 1000`, under the ALSA source's 2009 and well under
  `rnnoise_source`'s 3000. The reasoning is the mirror of D2's: a processed local mic is the
  right thing to hand an application that did not ask for anything in particular, and a source
  that is silent whenever a process on *another machine* is not running is the wrong thing.
  Inherited by autoconnect, its failure mode reads as "my mic stopped working" on any day the
  sender was not started. It has to be chosen by hand, which is the point.
- **D9 (2026-08-26, recorded here 2026-09-04) - the 5080's HDMI sink is the TV's pin, pinned
  by profile.** `hdmi-tv-sink.nix` sets `device.profile = output:hdmi-stereo-extra1` on the
  card at PCI 01:00.1. ALSA exposes one stereo sink on that card at a time and the profile is
  the choice of screen: the first pin is the LG on DP-3, which has no speakers anyone uses,
  the second is the TV. The LG arriving on the card had pushed the TV to `extra1` while the
  sink kept its node name, so device-manager's "TV speakers (HDMI)" lane selected cleanly and
  played to a silent monitor. `device.profile` rather than a priority rule because
  `find-best-profile.lua` honours availability: unplug the TV and the sink falls back on its
  own. A profile picked by hand still outranks it (`device.restore-profile` stays on). Like
  D7 this declares where playback goes, not what it measures.

## Evidence

Measured on this hardware, same speaker and distance throughout. Levels only; no capture was
retained.

**Noise floor, by stage**

| path | floor |
| --- | --- |
| raw mic as found, +50 dB | -47.63 dBFS |
| raw mic, +23 dB | -72.42 dBFS |
| full chain, no speech | -116.70 dBFS |

**What the high-pass does**, raw against high-pass-only, recorded simultaneously:

| band | change |
| --- | --- |
| 20-60 Hz | -36.1 dB |
| 60-125 Hz | -14.2 dB |
| above 125 Hz | about -3 dB |

A band aggregate depends on where the energy sits inside the band, so those first two
numbers move by ten decibels or so with the analysis frame length. The robust statement
is the filter's own response, which is arithmetic rather than measurement: a second-order
90 Hz high-pass is **14.3 dB down at 40 Hz, 19.1 dB down at 30 Hz, and 3 dB down by
125 Hz**. The measurements bracket that; the conclusion does not depend on which
aggregation you prefer.

**What RNNoise costs speech**, after correcting a 170 ms offset between the two captures
(the uncorrected comparison reads as wild 15 dB-variance nonsense and is the trap here):
median -6.47 dB, p25 to p95 spanning -6.94 to -5.89 dB, and flat to within 1.5 dB from
100 Hz to 8 kHz. **A level drop, not a change in timbre**, which is what makes it safe to
compensate with fixed gain.

**Final state**, speaking normally with a raised moment:

| | raw at the converter | `rnnoise_source` |
| --- | --- | --- |
| speech peak | -7.78 dBFS | -8.78 dBFS |
| samples at full scale | 0 | 0 |
| between words | -56.89 dBFS | -62.54 dBFS |

## Landmines

- **`device.routes.default-source-volume` is linear; `wpctl` is cubic.** WirePlumber's own
  sink default of `0.064` is `0.4` cubed. Pasting a wpctl reading straight into the rule
  sets it four times too hot.
- **WirePlumber's saved state outranks a declarative setting.** A saved
  `default.configured.audio.source` in `default-nodes` beats `priority.session` outright, so
  on a machine that already has that entry the Nix value does nothing until it is cleared or
  replaced; verified by deleting it and confirming the declared source came back. The same
  held for route volume in `default-routes` until D7 turned route state off - that file is
  now neither written nor read, and the stale copy on disk is inert.
- **A malformed filter graph takes `pipewire.service` down with it**, because the module is
  mandatory. Never edit the graph and rebuild blind.
- **Anything that autoconnects to the default source now lands on `rnnoise_source`.** With
  the filter as default, a second filter-chain added later will chain onto it and
  double-process unless it pins its own target. This was hit while testing.
- **`remote_mic` is present in the device list whether or not anything is sending to it.** A
  network source exists as soon as PipeWire loads the module, so selecting it while the Mac's
  sender is not running gives silence, not an error and not an absent device. That is normal
  and is not a fault in this chain.

## How to re-measure

The graph can be validated without risking the running daemon: `pipewire -c <file>` runs a
config as an ordinary client, so a bad graph fails there instead of killing the service. Use
distinct node names so nothing collides.

Levels come from `pw-record --target=<node> --format=f32`, one process per path started
together so both see the same input, then RMS and per-band energy off the result. Two things
matter and are easy to get wrong: capture in float, because at these levels the processed
output quantises to literal zeros in 16-bit; and cross-correlate before comparing the two
paths frame by frame, because the suppressor adds latency and the recorders do not start
together.

The scripts are in `tools/`, standard library only so they run without an environment
being solved first: `mic-capture.sh` records both paths together, `mic-levels.py` reports
one file, `mic-compare.py` does the aligned two-path comparison, and `mic-gain-sweep.sh`
walks the slider and reads the hardware back. The evidence they produced is in
`measurements/2026-08-21/`, with the conditions it was taken under in the `NOTES.md`
beside it. The captures themselves are not committed, for the reason given there.

## Not covered

- **The playback path is declared but not characterised.** D7 sets where it starts and D9
  which HDMI pin it reaches; nothing below that was measured. As found on 2026-08-21: `Master` at 89% (-7.50 dB), `Line Out` at
  100%, `Headphone` off, `Auto-Mute Mode` enabled, `Loopback Mixing` disabled, `PCM` at
  0 dB. Recorded so a later change has a baseline, not because it was assessed.
- **Headroom against a genuine shout is untested.** The confirming take peaked at a normal
  speech crest, so the 8.8 dB of headroom held but was never stressed. If a loud moment in a
  game ever clips, the single knob is the capture volume in `mic-gain.nix`.
- **Only this codec is tuned.** The capture rule matches PCI sound cards by regex, so a USB
  or Bluetooth mic keeps its own range and is unaffected.
- **`remote_mic` is entirely unmeasured.** Its level, noise floor and latency are unknown, no
  processing is applied to it, and nothing here says how it compares to the local chain. Its
  receive path was verified to decode correctly and no further; the record of that is in
  `remote-desktop/2026-08-25_client-microphone.md`.
