# Device management: Display Manager becomes Device Manager

The subsystem changed name today because what the machine is responsible for changed:
the application built yesterday
([`2026-08-18_display-manager-design.md`](./2026-08-18_display-manager-design.md), still
the reference for everything display-shaped) grows three surfaces - sound, microphone,
Bluetooth - and the display-only name stopped being true. One rename, done before the
first activation, which is the cheapest moment it will ever have: nothing was switched,
so no plugin id, config path, or unit name existed anywhere outside the repo.

**Device Manager owns the session's peripherals**: what you see (displays), what you
hear (sinks), what hears you (sources, and the dictation stack listening to them), and
what connects wirelessly (Bluetooth). The boundary against Disk Manager stays sharp -
disks are hardware the *system* is stored on; these are hardware the *session* talks
through. Everything in the display design doc carries forward unchanged: the CLI is the
brain, roles and fallbacks, the DDC rules, the streaming pages.

## 1. The new surfaces, and the canonical tools under them

The rule for every new surface: the canonical Linux control plane, read and driven
through the tool that owns it, never a reimplementation. This machine already runs
PipeWire and BlueZ; nothing new is invented, the app is a face over what is already
true.

- **Sound** - PipeWire via WirePlumber's `wpctl`. One `wpctl status` read carries every
  sink and source with id, default marker, volume and mute; sets go through
  `wpctl set-volume / set-mute / set-default`. The deep configurator is **pavucontrol**
  (canonical PipeWire mixer, works over pipewire-pulse), launched, not replaced.
- **Microphone** - the same `wpctl` source list, plus two things no mixer shows: **who
  is capturing right now** (`privacy-status`, the endpoint-security collector the bar's
  privacy dot already runs) and **the dictation stack** - voxtype's three user units
  (`voxtype`, `voxtype-ptt-watcher`, `voxtype-duck`), its daemon state from
  `voxtype status --format json --extended` (model, device, backend), and its
  configurator (`voxtype configure`, a TUI, launched in the house terminal).
- **Bluetooth** - BlueZ via `bluetoothctl` (adapter `show`, `devices`, per-device
  `info`). Actions are power, connect, disconnect. The GUI configurator is
  **blueman-manager**, enabled the canonical NixOS way (`services.blueman.enable`,
  which ships the D-Bus service the manager needs).

## 2. Decisions

- **D7 - rename, not a second app.** Sound and Bluetooth are small surfaces; a sixth
  and seventh application would be furniture. They are pages in the one window that
  owns the session's periphery.
- **D8 - external configurators are launched, never absorbed.** pavucontrol,
  blueman-manager, Sunshine's web UI, voxtype's TUI: each is the canonical tool for
  deep configuration and each gets a button. The app shows state and carries the
  everyday actions; the moment a task outgrows them it lands in the real tool, not in
  a reimplementation that would trail it forever.
- **D9 - mic capture state reuses `privacy-status`.** One collector already answers
  "who is listening" for the security bar dot; the Microphone page reads the same
  answer rather than growing a second PipeWire walk with different bugs.
- **D10 - volume actions are bounded 0-100.** wpctl accepts amplification above 1.0;
  the CLI refuses it. Boosting past unity is a pavucontrol decision, made in the tool
  that shows you the headroom.
- **D11 - Bluetooth powered-off is `off`, not `warn`.** A radio deliberately off is a
  posture, not a degradation. Amber is reserved for a powered adapter that cannot be
  read.

## 3. Health

Three new surfaces join the rollup, graded conservatively like the rest:

- **sound** - `bad` when wpctl cannot reach PipeWire (the session's audio is down),
  `warn` when no default sink exists, else `ok`. Muted is `ok`: muted is a choice.
- **mic** - `warn` while something is actively capturing (same semantics as the
  security suite's privacy surface: not wrong, wants awareness) or when any voxtype
  unit is down, else `ok`.
- **bluetooth** - `off` when the adapter is absent or deliberately unpowered (D11),
  `warn` when bluetoothctl cannot answer a powered adapter, else `ok`.

## 4. Costs

Measured (strace -f -c, 2026-08-19), per section: audio 5 execve (one wpctl, one awk,
validation), bluetooth 11 (adapter + device list + one info per device), mic 8
(privacy-status, one `systemctl show` covering all three voxtype units, validation).
The default overview lands at 40.

**`voxtype status` measured ~45 execve of its own** - the voxtype CLI shells out
internally - so the daemon detail became its own `dictation` section in the DDC tier:
read when the Microphone page opens, never on the poll path. The cheap `mic` section
keeps the units, which carry the health signal. The bar capsule keeps reading only
outputs plus streaming and is unaffected.

## 5. Rollout

Rename lands first (one commit: moves, ids, option, integration points - including the
apps-group capsule and bar-order, which both carried the old plugin id). Then the CLI
sections, then the pages, then the nix packaging (pavucontrol system-wide,
`services.blueman.enable`). Verified against the live machine before the first switch,
which activates the whole application at once.

## 6. Audio lanes and the second lane (2026-08-22)

The Sound surface grew a model: every sink is a **lane**, the default sink is the
selected lane, and the Moonlight stream is one of them (Sunshine's per-session stereo
sink — the mechanics and the incident that forced this are in
`../remote-desktop/2026-08-17_sunshine-design.md`). New collector `lanes` (pw-dump:
node names, the Sunshine capture pin, the mirror), new actions `duo` and
`stream-repin`, and declared labels in `my.desktop.deviceManager.audioLanes`.

- **D12 — labels key on PipeWire node names, declared in the module.** wpctl prints
  only human descriptions, which move with driver updates; the node name is stable and
  is also what the collector joins on. Labeling, never filtering: an unnamed sink
  still lists under its wpctl description.
- **D13 — the surround sinks are hidden in the app, not removed from the graph.**
  Sunshine's 5.1/7.1 buckets carry nothing for a stereo client, but its sink-flip
  mechanic requires all three of its sinks to exist, so the graph keeps them and only
  the Sound page hides them (`stream-unused`). The CLI's `audio` stays complete.
- **D14 — two lanes at once is a manual act, not a mode.** `duo` starts a transient
  user unit (`audio-duo`, pw-loopback): tap on the default sink's monitor — upstream
  of sink volume, so each lane keeps its own dial — playback pinned to the one chosen
  second lane, `node.dont-reconnect` so a vanished target strands the mirror rather
  than doubling into the default, and stream-restore opted out on both ends. Gone at
  `duo off` or logout. The CLI refuses the default sink as the target (it would double
  itself).
- **D15 — a moved capture is state, not mystery.** The lanes collector reports whether
  Sunshine's capture is still pinned (`isolated`); the sound surface grades a moved
  capture warn, and `stream-repin` deletes the stray target metadata. This is the same
  REQUESTED-versus-EFFECTIVE posture the warmth collector takes.

**Health:** `sound` adds one warn — a live Sunshine capture that is not isolated.

**Cost:** `lanes` joins the default overview at +3 execve (one pw-dump, its jq, the
lane-map read), because the isolation state must be on the poll path: a Sound page
that reads green while every lane leaks to the stream is the exact wrong answer.
