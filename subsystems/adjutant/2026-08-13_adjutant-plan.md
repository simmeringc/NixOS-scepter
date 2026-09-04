# 2026-08-13_adjutant-plan.md: the Adjutant, a resident system AI

_Snapshot: 2026-08-13. Status: PLANNED, no code yet. A talking head that administers this
machine, announces what the other agents are doing, and gives the desktop a voice. Named for
the Terran Adjutant, which is the reference the whole aesthetic is copied from. Sits beside
Airlock (`subsystems/security/plans/2026-08-08_os-update-security-plan.md`) rather than inside it: Airlock is a
gate, the Adjutant is a presence, and the two meet at exactly one place (§7)._

## The question

Every agentic tool on this machine is silent and text-shaped. Claude Code finishes a task and
the only signal is a terminal that stopped scrolling. Airlock builds a candidate at 3am and
waits a week for someone to read `airlock report`. Restic either backed up last night or it
did not. The information exists, it is well structured, and none of it reaches me unless I go
and look.

So the honest framing is not "build an AI assistant". It is: **this system already knows a
great deal about itself and has no mouth.** Nearly every organ the Adjutant needs is already
in this repo. There is a headless Claude pass (Airlock), a live option-lookup MCP server, a
local speech recognizer with a hold-to-talk trigger (voxtype), three Quickshell surfaces (one
System Settings window since 2026-08-29, `desktop/system-settings/`) with an established
data-plane convention, a compositor with a full IPC, and a security posture
that already writes structured JSON about itself. What is missing is a voice, a face, and one
place for events to arrive.

That is the whole project. It is smaller than it sounds, and it is worth stating up front
that the hard part is not the AI. It is the face.

## What she is made of

Four organs, deliberately separable, in the Airlock decomposition (the CLI owns the logic and
the GUI is a face, never a brain):

| Organ | What it is | Owns |
|---|---|---|
| **Voice** | `adjutant say` | text to a played WAV, plus a lipsync envelope |
| **Face** | Quickshell HUD, window, bar capsule | drawing her; holds no state of its own |
| **Mind** | `adjutant ask`, headless `claude -p` | reasoning about this machine |
| **Nerves** | one socket, many senders | how anything on the box reaches her |

Each is useful alone. The voice is useful with no face and no mind. The nerves plus the voice
are the feature actually asked for ("talk to me when an AI terminal is finished") and need no
model at all. That ordering is the build order in §8, and it is not an accident.

---

## 1. The voice

### The numbers, measured

Not estimated. Run on this machine on 2026-08-13, `sherpa-onnx` 1.13.3 from nixpkgs, on the
`vits-piper-en_US-amy-low` model, four threads, CPU only:

| Stage | Tool | Time | For |
|---|---|---|---|
| Synthesis | `sherpa-onnx-offline-tts` | **68 ms** | 5.59 s of speech (RTF 0.012) |
| Effects chain | `sox`, four passes | **29 ms** | the same clip |
| Lipsync envelope | python + numpy | **126 ms** | 298 frames at 30 Hz, 2.1 KB of JSON |
| Process wall time | including model load | 0.59 s | cold |

Under a quarter second of compute from text to a playable, mouth-synced line. The GPU is not
involved and does not need to be. This is the number that makes an interrupt-driven talking
head viable instead of a novelty that lags every event by two seconds.

### Model choice, and why the "worse" model wins

The 2026 local-TTS field ranks roughly Chatterbox > Kokoro > Piper on raw naturalness, and
every one of those reviews is measuring the wrong thing for this use. **We are deliberately
running the output through a vocoder to make it sound like a machine.** Naturalness that the
effects chain then destroys is naturalness paid for and thrown away. The effects chain is a
great equalizer, and it argues for the fastest, smallest model that carries a clean female
timbre.

Ranked, with the trade-off named:

1. **Piper VITS via sherpa-onnx (recommended start).** 79 MB on disk, RTF 0.012, one nixpkgs
   package, no Python. Raw output is dated. After the chain it is indistinguishable from the
   alternatives, because the chain is doing the character work.
2. **Kokoro via sherpa-onnx (upgrade path).** Same binary, same flags shape (`--kokoro-model`,
   `--kokoro-voices`, `--kokoro-tokens`, `--kokoro-data-dir`, `--sid`). 686 MB for the
   English-only v0.19 with 11 voices. Better raw prosody. Swap in later by changing flags, not
   architecture. Worth it only if the dry voice starts mattering.
3. **ZipVoice or PocketTTS with `--reference-audio` (the endgame, with a caveat).** Both are
   zero-shot voice cloning, both run in the same `sherpa-onnx-offline-tts` binary on CPU, and
   both would reproduce a specific voice from a short reference clip. This is how you get an
   Adjutant that actually sounds like *the* Adjutant. The caveat is real and should be said
   plainly rather than discovered later: cloning Blizzard's voice performance is fine as a
   private artifact on one machine and is not something to publish, and this repo is public.
   Clone a reference you own, or keep the clone off GitHub. Do not put a cloned reference WAV
   in this repo.

Do not reach for Chatterbox or XTTS. They are GPU Python stacks that are not in nixpkgs, and
they would trade a 79 MB single-binary dependency for a torch closure, to produce naturalness
that gets vocoded away.

### The effects chain, tested

This chain runs in 29 ms and is the entire character. It is four `sox` passes because the ring
modulator needs a wet/dry mix and `sox` cannot do that in one pass:

```bash
# 1. Body: headroom, pitch down ~1 semitone, comms band, presence bump, flat machine dynamics.
sox raw.wav dry.wav -D gain -7 rate 22050 pitch -120 highpass 170 lowpass 5400 \
    equalizer 2400 2q +4 compand 0.02,0.20 -50,-45,-30,-12,-10,-6 -6

# 2. Wet: amplitude modulation at 62 Hz. This is the vocoder tell.
sox dry.wav wet.wav -D synth sine amod 62

# 3. Mix the shimmer UNDER the voice. Above ~0.5 she becomes a Dalek.
sox -D -m -v 1.0 dry.wav -v 0.42 wet.wav mixed.wav

# 4. Metal and air: doubling, a slow flange, a small room, normalize.
sox mixed.wav out.wav -D chorus 0.7 0.92 46 0.35 0.28 2 -t \
    flanger 0 2 0 68 0.6 sine 26 lin  reverb 22 55 38 100 0 -3  gain -n -1.5
```

Notes that cost time to find. `-D` disables dither, which otherwise clips on every pass and
prints a warning per stage. `gain -7` at the head buys the headroom that the compander and the
mix then spend. The `amod` mix ratio is the single most character-defining number in the file,
so it belongs in a declared option, not baked into the script.

Playback is `pw-play` (already on PATH from PipeWire). Do not add a second audio stack.

### Where the models live

App-managed cache in `~/.local/share/adjutant/models/`, fetched once by `adjutant voice
install`. This follows the voxtype precedent exactly (`ai/voxtype/voxtype.nix` does the same
for Parakeet) and for the same reason: a `fetchurl` of a 686 MB model is a reproducible closure
nobody wants, plus a hash to maintain forever. Voice model files are cache, not config.

---

## 2. The face

This is the hard part, and the part where a bad decision is expensive later.

### Three surfaces

- **The HUD.** A small `PanelWindow` (wlr-layer-shell), bottom-right, `exclusiveZone: 0`, with
  `mask` set to an empty `Region` so every click passes through to the window underneath. She
  lives on the desktop rather than being a window you manage. Quickshell's `activate_linux`
  example is the working reference for exactly this shape.
- **The window.** A `FloatingWindow` opened by `adjutant gui`, same skeleton as Airlock's
  (since 2026-08-29 the System Settings window, `desktop/system-settings/app/shell.qml`,
  which absorbed it): the large head, the transcript, the event feed, and the system state
  she is watching. This is nearly free because the pattern already exists in the repo, down
  to the `onClosed: Qt.quit()` landmine at the top of that shell.
- **The bar capsule.** A Noctalia plugin, id `sc-adjutant` (the `sc-` prefix is mandatory,
  see `privacy-indicator.nix`), showing her state, click to open the window or start
  push-to-talk.

### The five states

What makes a face read as a sci-fi AI is not fidelity. It is that it is never inert and that
its state is always legible at a glance:

| State | Read |
|---|---|
| `dormant` | dim, low alpha, slow drift, occasional blink |
| `listening` | ring pulse, brightened, mouth still |
| `thinking` | rotating reticle, eyes half, faint scan sweep |
| `speaking` | mouth driven by the envelope, bloom tracks amplitude |
| `alert` | hue shift to amber or red, faster flicker, glitch band |

Five states is the whole design. Everything else is decoration.

### How she is drawn: layered sprites, not procedural geometry

The tempting approach is to draw the head procedurally with QML `Shape` and a shader. Resist
it. Procedural faces made by programmers look like procedural faces made by programmers, and
the iteration loop on "make her prettier" runs through code rather than art.

The recommendation: **the art is a set of layered PNGs, and the QML is purely a compositor of
those layers.** Base head, three eye states, six mouth visemes, one scanline tile, one glitch
band. The code never knows what she looks like, so the art can be regenerated or commissioned
and swapped without touching a line of QML. Layers stack as `Image` elements inside an `Item`,
with `QtQuick.Effects.MultiEffect` supplying blur, glow, and colorization. `MultiEffect` ships
with Qt 6.5+, needs no custom shader, and gets 80% of the hologram look.

Scanlines are a tiled `Image` with an animated `y` offset. Flicker is an `opacity`
`SequentialAnimation` with randomized intervals. Chromatic fringe is two colorized copies
offset by a pixel. None of that needs GLSL.

### The Qt 6 shader wrinkle, if a custom shader is ever wanted

Worth writing down now because it is not obvious and it violates a repo convention. Qt 6 does
not accept inline GLSL. `ShaderEffect` takes a URL to a **precompiled `.qsb`** file, produced
by the `qsb` tool from `qt6.qtshadertools` at build time. In this repo that means a
`runCommand` derivation over the `.frag` sources.

The consequence: **shaders cannot use the out-of-store-symlink live-edit convention** (README
§6.3). QML edits stay live; shader edits need a rebuild. That asymmetry is a good enough reason
on its own to stay on `MultiEffect` until a shader genuinely earns its rebuild.

### Lipsync

Rhubarb Lip Sync is the obvious tool and is **not in nixpkgs**. Packaging it is a side quest.

The pragmatic path, already tested above: compute an RMS envelope from the rendered WAV at
30 Hz, gamma it (`^0.6`, so the mouth opens sooner and the motion reads at small sizes),
normalize to peak, and ship it beside the WAV as a 2 KB JSON array. The face walks the array
from playback start. Amplitude lipsync is exactly right for a robotic hologram, where nobody
expects to read lips.

Phoneme-accurate visemes were investigated and are not free. `espeak-ng` emits phoneme
mnemonics with `-x --pho`, verified on this machine, but **durations only for mbrola voices**,
so `--pho` alone does not give timings. Getting real visemes means packaging Rhubarb or wiring
an mbrola voice. Defer it. If the mouth ever looks wrong, the fix is better art, not better
timing.

---

## 3. The mind

### Use the CLI, not the Agent SDK

The Claude Agent SDK is the more obvious tool and is the wrong one here. Its overview page
states that Anthropic does not permit third-party products to use claude.ai login or
subscription rate limits, and directs SDK users to API keys. For a personal resident agent
that talks all day, that means metered billing, a new API key, a new sops secret, and a Python
or Node dependency stack.

Headless `claude -p` avoids all four. It rides the subscription already being paid for, needs
no key, and **the precedent is already in this repo**:
`security/security-manager/update-pipeline.sh:421` (Airlock's pipeline, under its later
name) runs `timeout 900 claude -p ...` for its triage pass and degrades honestly to `agent=skipped` when
the CLI is absent. Copy that.

Verified against the installed CLI (2.1.222), the flags that matter:

| Flag | Why |
|---|---|
| `--output-format stream-json --include-partial-messages` | speak sentence one while she is still thinking |
| `--input-format stream-json` | a persistent session you feed, which is the daemon shape |
| `--append-system-prompt` | the persona, without discarding Claude Code's own prompt |
| `--session-id <uuid>` / `--resume` | she remembers the last thing you talked about |
| `--allowedTools` / `--disallowedTools` | the safety envelope (§7) |
| `--model` | two lanes, below |
| `--json-schema` | structured verdicts for the reflex lane |

Auth for a systemd user service is `claude setup-token`, which issues a long-lived
subscription token. No API key anywhere in this design.

### Two lanes, because one model is the wrong answer

- **The reflex lane.** "A session just ended, is this worth speaking, and in one sentence?"
  Fires many times an hour. Haiku 4.5, `--json-schema`, a short timeout, and a **canned
  fallback line** on timeout so a slow model never means silence. Cost per event has to be
  near zero or the whole feature becomes something to turn off.
- **The sysadmin lane.** `adjutant ask "why did the rebuild fail"`. Opus or Sonnet, run with
  `cwd` = `~/nixos`, which means she picks up this README, the global CLAUDE.md, SOUL.md,
  every skill, and the `mcp-nixos` server for free. She is a master of this system because she
  reads the same source of truth every other agent here reads. No separate knowledge base, no
  RAG, nothing to keep in sync.

The single most important design rule in this section: **the hook must never call a model
synchronously.** The hook hands the raw event to the daemon and exits. The daemon decides
whether to escalate. Anything else puts model latency in the path of every finished turn.

### Persona

`persona.md` beside the module, out-of-store symlinked for live editing, injected via
`--append-system-prompt`. It is the Adjutant's SOUL.md and it should be short. Clipped,
formal, faintly military, never chatty, addresses the user by rank. "Session complete" not
"All done! Let me know if you need anything else."

Spoken text and displayed text are different media, and the persona file must say so: no
markdown, no lists, no code, no paths read aloud character by character. One sentence, under
about fifteen words, or she becomes something you mute.

---

## 4. The nerves

### One bus

Everything that wants her to speak writes one JSON line to a socket at
`$XDG_RUNTIME_DIR/adjutant/bus`. A single user daemon owns the queue and owns three things
that are easy to get wrong if every caller does them itself:

1. **Serialization.** Never two voices at once. A queue with priorities, where `alert`
   preempts and `chatter` is dropped when the queue is deep.
2. **Coalescing.** Covered below, and it is the requirement most likely to be discovered the
   hard way.
3. **Face state.** The daemon is the only writer of what the face displays, so the HUD, the
   window, and the bar capsule can never disagree.

A new event source anywhere in this config then costs three lines of shell. That is the
property worth designing for.

### The Claude Code hooks

This is the feature originally asked for, and it is the cheapest thing in the document. Hooks
can be declared in the **system managed-settings policy file**, which this repo already owns
at `/etc/claude-code/managed-settings.json` (`ai/claude/claude-code.nix`). So the wiring is
pure Nix and does not touch the app-managed `~/.claude/settings.json`.

Verified against the current hooks reference:

| Event | Matcher | Spoken result |
|---|---|---|
| `Notification` | `agent_completed` | "The nixos session is finished." The primary trigger. |
| `Notification` | `agent_needs_input` | "The dragonstar session is waiting on you." |
| `Stop` | none | one-line summary of `last_assistant_message`, reflex lane |
| `StopFailure` | `rate_limit\|overloaded` | "The nixos session stalled. Rate limited." |
| `SubagentStop` | none | off by default. Fires constantly and is pure noise. |
| `PermissionRequest` | none | optional, and genuinely useful when away from the desk |

Every one of them is `"async": true` and runs `adjutant notify --event <name>` reading the
event JSON on stdin. Nothing blocks a session, and if the daemon is dead the write fails
silently and Claude Code never notices.

**One implementation problem to solve before writing any of it.**
`environment.etc."claude-code/managed-settings.json".text` is a string, and two modules cannot
both set it. The Adjutant needs to contribute hooks to a file `claude-code.nix` already owns.
The fix is to refactor `claude-code.nix` to build that file from a mergeable option (an
attrset, for example `my.ai.claude.managedSettings`), serialized in one place. Do that
refactor first, as its own commit, before the Adjutant lands.

### The multi-session problem

Parallel Claude Code sessions are normal on this machine and already have consequences
elsewhere in this repo. Five sessions finishing in the same minute must not produce five
overlapping announcements.

Three rules, all in the daemon:

- **Name sessions by `basename $cwd`**, so she says "the nixos session" and "the dragonstar
  session" rather than a UUID.
- **Coalesce within a window.** Two or more completions inside about eight seconds collapse to
  "Three sessions finished." with the detail available in the window.
- **Suppress the foreground.** If the finished session's terminal is the focused window (ask
  `niri msg`), stay quiet. I am already looking at it.

That third rule is what separates this from every notification system that gets muted in a
week.

### Other senders, free once the bus exists

`airlock pull` finishing a candidate. `restic` failing (which today only surfaces in the
backup-status bar widget). `usbguard` seeing an unknown device. `ram-alert` firing.
`nixos-rebuild` succeeding or failing. Thermals. All of these already produce structured
output. None of them currently say anything.

---

## 5. Voice in

Reuse voxtype. It already runs Parakeet locally, already owns a hold-to-talk trigger, already
ducks other audio, and already has the input-group permissions. A second speech recognizer
would be pure duplication.

The clean addition is a second bind (hold `Super+A`) that routes the transcription to
`adjutant ask` instead of typing it. That is a small patch to the existing middle-mouse PTT
watcher, not a new stack.

**Wake word is a separate decision and should default to off.** `sherpa-onnx` ships
`sherpa-onnx-keyword-spotter-alsa` in the same package already being installed, so "Adjutant"
as a wake word is technically free. It is not free in posture. This config has a privacy
indicator dot in the bar specifically because an always-live microphone is a thing worth
knowing about, and turning one on permanently to save a keypress is a bad trade in a repo that
took the time to build that dot. Ship it behind
`my.ai.adjutant.wakeWord.enable = false` and make the privacy dot light up when it is on.

---

## 6. The Nix shape

Foldered together (module and its data files):

```
modules/features/ai/adjutant/
├── adjutant.nix          # options, both class blocks, systemd units
├── adjutant.sh           # voice: synth, effects, envelope, playback
├── bus.sh                # the daemon: queue, coalescing, face state
├── mind.sh               # claude -p lanes, persona injection
├── main.sh               # usage + dispatch (composed LAST, as in airlock.nix)
├── persona.md            # her SOUL.md, out-of-store symlinked
├── hud/                  # Quickshell layer-shell HUD
├── app/                  # Quickshell FloatingWindow, Airlock's skeleton
├── plugin/               # Noctalia bar capsule, id sc-adjutant
└── art/                  # the layered PNGs
```

Options under `my.ai.adjutant.*`, in the `my.*` namespace, gated on roles:

| Option | Default | Notes |
|---|---|---|
| `enable` | false | staged, off until Phase 0 is verified |
| `voice.model` | `"piper-amy"` | swap to kokoro without touching the module |
| `voice.character` | `0.42` | the `amod` mix ratio, the one number that defines her |
| `face.enable` | `roles.graphical` | the voice works headless |
| `mind.enable` | true | degrades to `mind=skipped` without the claude CLI |
| `mind.model` | `"sonnet"` | sysadmin lane |
| `mind.reflexModel` | `"haiku"` | the many-times-an-hour lane |
| `hooks.enable` | true | the managed-settings contributions |
| `wakeWord.enable` | **false** | §5, a deliberate posture decision |

Cross-layer feature: `flake.modules.nixos.adjutant` owns the managed-settings
hook contributions, `flake.modules.homeManager.adjutant` owns the daemon, the QML surfaces,
and the desktop entry. The CLI installs **system-wide**, like `airlock` and `privacy-status`,
because the Noctalia bar is a user service that resolves `/run/current-system/sw/bin`.

---

## 7. The safety envelope

Airlock exists because nothing on this system updates itself. An agent with a voice and a
shell would quietly undo that, so the boundary has to be stated before any code.

**There is exactly one irreversible action on this box, and she does not have it.**
`nixos-rebuild switch` is Airlock's door. The Adjutant may run `nixos-rebuild build`,
`nix flake check`, `statix`, `deadnix`, and `nix store diff-closures`. She may write to a
branch. She may say "the change builds clean, apply it?" She may not switch, and she may not
`airlock apply`. Applying stays a human pressing a button, which is the entire premise of
Part 2 of the security plan.

**Prompt injection is a live concern, not a footnote.** She reads journal output, build logs,
commit messages, and eventually web content, then acts with a shell. That is the confused
deputy problem the ingest plan (Part 3) already names for a different corpus. Consequences:
never `--dangerously-skip-permissions`, an explicit `--disallowedTools` list covering the
destructive verbs, and untrusted text entering the reflex lane goes in as data with a
`--json-schema` constraining the output, never as free instructions.

**She speaks by default and acts on request.** The proactive lane (§8 Phase 5) watches and
narrates. It does not remediate. An agent that fixes things unprompted is how a system drifts
away from its config, which is the failure mode this entire repo is built to prevent.

---

## 8. Build order

Staged in this repo's tradition (`backlog/2026-08-19_staged-rollout.md`): each phase is useful standing alone, and each proves
the layer under it.

| Phase | Lands | Verified by |
|---|---|---|
| **0. Voice** | `adjutant say "..."` works. No face, no mind. | She says a line and it sounds right. Tune `voice.character` here, not later. |
| **1. Nerves** | bus daemon, `adjutant notify`, managed-settings hooks. **The feature actually asked for.** | Finish a Claude session in another terminal and hear about it. Five at once and hear about it once. |
| **2. Face** | HUD, window, bar capsule, envelope lipsync. | She is on screen, click-through, and her mouth matches. |
| **3. Mind** | `adjutant ask`, both lanes, persona, sessions. | She answers a real question about this repo, correctly, out loud. |
| **4. Voice in** | `Super+A` push-to-talk into `adjutant ask`. | A spoken question gets a spoken answer. |
| **5. Proactive** | Airlock, restic, thermals, disk pressure on the bus. | A week passes and she said something useful and nothing annoying. |

The managed-settings refactor (§4) is a prerequisite for Phase 1 and should ship as its own
commit before it.

Phase 1 is the payoff and it needs neither a face nor a model. If the project stops after
Phase 1 it was still worth doing, which is the test a staged plan should pass.

## 9. Open questions

- **The art.** The largest unknown and the thing that decides whether this feels good or
  feels like a toy. Generated, commissioned, or drawn. Decide before Phase 2, because the
  layer list is the interface the QML is written against.
- **Does she use the mic while dictating?** voxtype holds the input during dictation. The
  Adjutant listening at the same time is either a conflict or a feature. Untested.
- **CUDA provider.** `sherpa-onnx-offline-tts` takes `--provider cuda`, and whether the
  nixpkgs build enables it is unverified. Irrelevant at RTF 0.012 unless a much heavier model
  is adopted later.
- **How much she should say.** The genuine failure mode. Every voice assistant dies of
  talking too much, and no amount of good engineering survives that. Start nearly mute.

## 10. References

Verified during this research pass on 2026-08-13.

- [Claude Code hooks reference](https://code.claude.com/docs/en/hooks): the event list,
  matcher syntax, and confirmation that hooks may be set in managed policy settings.
- [Claude Agent SDK overview](https://code.claude.com/docs/en/agent-sdk/overview): the
  subscription-auth restriction that decides §3 against the SDK.
- [sherpa-onnx TTS](https://k2-fsa.github.io/sherpa/onnx/tts/index.html) and its
  [Kokoro models](https://k2-fsa.github.io/sherpa/onnx/tts/pretrained_models/kokoro.html):
  model families, flags, and sizes.
- [Quickshell `Region`](https://quickshell.org/docs/v0.2.1/types/Quickshell/Region/) and the
  [`activate_linux` example](https://git.outfoxxed.me/quickshell/quickshell-examples/src/branch/master/activate_linux/shell.qml):
  the click-through mask, and a working desktop overlay to copy.
- [Qt Shader Tools overview](https://doc.qt.io/qt-6/qtshadertools-overview.html): why Qt 6
  needs precompiled `.qsb` and inline GLSL is gone.
- In-repo prior art that this design copies rather than reinvents:
  `security/security-manager/` (`security-manager.nix`, `update-pipeline.nix`: the CLI plus
  plugin composition and the `sc-` plugin prefix; the app half lives in
  `desktop/system-settings/` since 2026-08-29), `ai/voxtype/voxtype.nix` (models as app-managed
  cache, state-file watchers, user services under `graphical-session.target`), and
  `ai/claude/claude-code.nix` (the managed-settings policy file).
