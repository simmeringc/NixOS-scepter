// Devices section store: the single owner of the display snapshot, ported whole from
// Device Manager. The window is a face, not a brain: everything here is a read of
// `device-manager <section> --json` or a spawn of the same commands a terminal user
// would type, with every gate enforced by the CLI.
//
// Lazy start, the suite contract: nothing here runs until the shell calls start() on
// first navigation into this section, so an open window costs nothing for a section
// never visited. The three event followers, the typography read and every timer gate
// on started; start() is idempotent and fires the initial full refresh. Followers
// start by assignment rather than by binding: a Process resets its own running
// property to false when it exits, and the capped revive path sets it back to true by
// assignment, so a binding would be silently broken either way.
//
// Refresh model, per the design doc's cost tiers:
//
//   EVENT-DRIVEN  DRM hotplug, via a persistent udevadm monitor on the drm subsystem.
//                 The TV powering on IS a uevent, so the Overview reacts within the
//                 debounce rather than a poll later.
//   EVENT-DRIVEN  streaming, via a tail -F on sunshine's own log: session start,
//                 disconnect and capture errors all log, so the log IS the change
//                 notification.
//   POLLED        the cheap snapshot every 10s as the belt-and-braces for silent
//                 state (a niri-side position change, a service dying quietly).
//   ON DEMAND     DDC brightness: an I2C transaction measured in hundreds of
//                 milliseconds. Read when the Brightness page opens and after a set,
//                 NEVER on a timer. Bus discovery is worse again (~9s) and runs only
//                 when a read fails or the operator asks.
//
// The warm layer rides the cheap snapshot: a unit state, a state file and Noctalia's
// settings are all cheap, and it is state a person changes by hand and expects the
// window to already know about.
//
// No opening brace above the pragma. See 2026-08-17_style-guide.md.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

Singleton {
  id: root

  // Lazy-start contract shared by every section store. Idempotent, so callers never
  // have to check; the shell calls it on every navigation into the section.
  property bool started: false

  function start() {
    if (started)
      return;
    started = true;
    // Assignment, not a binding (header note): a follower lives until it dies, and
    // the capped revive in the safety net is what brings one back.
    drmMonitor.running = true;
    sunshineMonitor.running = true;
    pwMonitor.running = true;
    // The one-time typography read, moved from app start to section start: nothing it
    // reads can move inside a session, and reading it here lets the health rollup
    // grade the surface before its page is ever opened.
    typographyProc.running = true;
    refresh();
  }

  // The merged snapshot. Partial refreshes MERGE into this (the CLI omits sections it
  // was not asked for), so the DDC read never blanks the cheap pages.
  property var overview: ({})
  property double lastRefresh: 0
  property double lastFullRefresh: 0
  property string lastError: ""
  readonly property bool refreshing: fullProc.running || ddcProc.running || rescanProc.running

  // "updating" that flashes on every routine poll is churn, not information. This goes
  // true only when a refresh has been running long enough to mean something is actually
  // slow (a DDC read, a rescan) - the pill stays a steady "live" otherwise.
  property bool slowRefresh: false
  onRefreshingChanged: {
    if (refreshing) {
      slowTimer.restart();
    } else {
      slowTimer.stop();
      slowRefresh = false;
    }
  }
  Timer {
    id: slowTimer
    interval: 1500
    onTriggered: if (root.started) root.slowRefresh = true
  }

  function mergeSnapshot(txt) {
    var j;
    try {
      j = JSON.parse(txt);
    } catch (e) {
      lastError = "could not parse device-manager output";
      return;
    }
    if (!j || typeof j !== "object") {
      lastError = "empty snapshot from device-manager";
      return;
    }
    // Reassign a NEW object: mutating in place would not re-evaluate bindings.
    var merged = {};
    for (var k in overview)
      merged[k] = overview[k];
    for (var n in j)
      merged[n] = j[n];
    // But only when something actually changed. An unconditional reassign makes every
    // Repeater rebuild its delegates on every poll - ten-second whole-page churn that
    // reads as flip-flopping when nothing moved. Stringify is a few KB every 10s.
    var snap = JSON.stringify(merged);
    lastRefresh = Date.now();
    lastError = "";
    if (snap === _lastSnap)
      return;
    _lastSnap = snap;
    overview = merged;
  }
  property string _lastSnap: ""

  Process {
    id: fullProc
    command: ["device-manager", "overview", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        root.mergeSnapshot(this.text);
        root.lastFullRefresh = Date.now();
      }
    }
    onExited: (code, status) => {
      if (code !== 0)
        root.lastError = "device-manager overview exited " + code;
    }
  }

  // DDC alone, merged into the same snapshot under its own key.
  Process {
    id: ddcProc
    command: ["device-manager", "overview", "--json", "--only", "brightness"]
    stdout: StdioCollector {
      onStreamFinished: root.mergeSnapshot(this.text)
    }
  }

  function refresh() {
    // The lazy-start gate: before the first navigation into this section, nothing may
    // spawn, and every timer and event path below funnels through here.
    if (!started)
      return;
    if (!fullProc.running)
      fullProc.running = true;
  }

  // The Brightness page calls this on open and the store calls it after a set. Nothing
  // else does, and no timer ever will (the design doc's D2 cost note). The on-demand
  // reads carry no started gate of their own: they are reachable only from this
  // section's pages, so a call is itself proof the section is in use, and gating them
  // would race the shell's start() on the first navigation.
  function refreshDdc() {
    if (!ddcProc.running)
      ddcProc.running = true;
  }

  // Voxtype daemon detail: `voxtype status` spawns ~45 processes of its own, so like
  // DDC it is read when the Microphone page opens and never on the poll path.
  Process {
    id: dictationProc
    command: ["device-manager", "overview", "--json", "--only", "dictation"]
    stdout: StdioCollector {
      onStreamFinished: root.mergeSnapshot(this.text)
    }
  }

  function refreshDictation() {
    if (!dictationProc.running)
      dictationProc.running = true;
  }

  // Typography: about twenty fc-match execs. Off the poll path not because it is slow
  // but because nothing it reads can move inside a session - fontconfig's rules are in
  // /etc and the stem-darkening probe is a process environment, and neither changes
  // without a rebuild plus a relogin, which ends this app. So it is read once at
  // section start (from start(), the lazy-start version of the old run-at-declaration
  // idiom) and again whenever the page opens.
  // The read having HAPPENED is tracked separately from its result, because "still
  // loading" and "asked and got nothing" look identical from the snapshot alone and the
  // page would otherwise wait for a first read forever. It is also the honest state after
  // a rebuild that added this section: the QML is a live symlink and the CLI is not, so
  // the page can exist for a moment against a CLI that has no typography to give it.
  property bool typographyRead: false

  Process {
    id: typographyProc
    command: ["device-manager", "overview", "--json", "--only", "typography"]
    stdout: StdioCollector {
      onStreamFinished: root.mergeSnapshot(this.text)
    }
    onExited: root.typographyRead = true
  }

  function refreshTypography() {
    if (!typographyProc.running)
      typographyProc.running = true;
  }

  // ---- event-driven triggers -------------------------------------------------------

  // DRM hotplug: a connector changing state is a udev event on the drm subsystem.
  // Debounced because one physical plug generates a small burst. Started from start(),
  // never at declaration: the monolith's lazy-start contract.
  Process {
    id: drmMonitor
    command: ["sh", "-c", "exec stdbuf -oL udevadm monitor -u -s drm 2>/dev/null"]
    stdout: SplitParser {
      onRead: () => drmPoke.restart()
    }
  }

  Timer {
    id: drmPoke
    interval: 800
    repeat: false
    onTriggered: if (root.started) root.refresh()
  }

  // Sunshine's log as the streaming change notification. -n0 so history is not
  // replayed; -F survives the log being rotated or the service recreating it.
  Process {
    id: sunshineMonitor
    command: ["sh", "-c", "exec tail -F -n0 \"$HOME/.config/sunshine/sunshine.log\" 2>/dev/null"]
    stdout: SplitParser {
      onRead: () => streamPoke.restart()
    }
  }

  Timer {
    id: streamPoke
    interval: 1000
    repeat: false
    onTriggered: if (root.started) root.refresh()
  }

  // PipeWire graph changes: a sink appearing, a default moving, a stream starting to
  // capture - all are graph events, so the Sound and Microphone pages react within
  // the debounce instead of a poll later. Same pw-mon fast path Security Manager's privacy
  // surface uses; stdbuf keeps it line-buffered through the pipe.
  Process {
    id: pwMonitor
    command: ["sh", "-c", "exec stdbuf -oL pw-mon 2>/dev/null"]
    stdout: SplitParser {
      onRead: () => pwPoke.restart()
    }
  }

  Timer {
    id: pwPoke
    interval: 600
    repeat: false
    onTriggered: if (root.started) root.refresh()
  }

  // Follower revival is CAPPED (2026-08-17_style-guide.md: bound every retry). If udevadm cannot
  // listen on this machine, an unconditional revive would respawn it every tick
  // forever - the exact unbounded-execve shape Disk Manager's bar capsule was caught
  // in. A healthy follower stays running and never spends the budget; one that dies
  // 30 times is broken, not slow, and the 10s poll below covers what it watched.
  property int drmRevives: 0
  property int logRevives: 0
  property int pwRevives: 0

  // The safety net, not the mechanism: catches silent state (a niri msg from a shell
  // moving an output, a service dying without logging) and revives dead followers.
  // Runs only once the section has started; triggeredOnStart makes the first tick
  // land the moment start() flips the gate.
  Timer {
    interval: 10000
    repeat: true
    running: root.started
    triggeredOnStart: true
    onTriggered: {
      if (!drmMonitor.running && drmRevives < 30) {
        drmRevives++;
        drmMonitor.running = true;
      }
      if (!sunshineMonitor.running && logRevives < 30) {
        logRevives++;
        sunshineMonitor.running = true;
      }
      if (!pwMonitor.running && pwRevives < 30) {
        pwRevives++;
        pwMonitor.running = true;
      }
      root.refresh();
      // Watchdog: every refresh path guards on `running`, so a wedged collector
      // would freeze the window silently without this.
      if (root.lastFullRefresh > 0 && Date.now() - root.lastFullRefresh > 120000)
        // Elapsed count: each tick is a new string so the error bar re-raises
        // after a dismissal while the wedge persists.
        root.lastError = "no snapshot in " + Math.round((Date.now() - root.lastFullRefresh) / 1000) + "s (a collector may be stuck)";
    }
  }

  // ---- actions ---------------------------------------------------------------------

  function term(cmd) {
    Quickshell.execDetached(["ghostty", "-e", "sh", "-c", cmd + "; ec=$?; echo; printf 'device-manager exited %s, press enter to close' \"$ec\"; read -r _"]);
    postAction.restart();
  }

  function detach(argv) {
    Quickshell.execDetached(argv);
    postAction.restart();
  }

  // Placement: session-temporary niri moves, safe to fire directly (a bad value
  // cannot outlive a niri restart, and each has a confirm modal in front of it).
  function place(name, x, y) {
    detach(["device-manager", "place", name, String(x), String(y)]);
  }

  function snap(name) {
    detach(["device-manager", "snap", name]);
  }

  function park(name) {
    detach(["device-manager", "park", name]);
  }

  function setBrightness(value, output) {
    detach(["device-manager", "set-brightness", String(value), "--output", output]);
    ddcAfterSet.restart();
  }

  function setContrast(value, output) {
    detach(["device-manager", "set-contrast", String(value), "--output", output]);
    ddcAfterSet.restart();
  }

  // The panel commits a DDC write near-instantly; one delayed read confirms it took.
  Timer {
    id: ddcAfterSet
    interval: 1500
    repeat: false
    onTriggered: if (root.started) root.refreshDdc()
  }

  // Bus discovery is ~9s of I2C probing, so it runs as a tracked Process rather than a
  // detach: the liveness dot has to say something is happening for that long, and the
  // DDC re-read has to wait for the new map rather than for a guessed timeout.
  Process {
    id: rescanProc
    command: ["device-manager", "ddc-rescan"]
    onExited: root.refreshDdc()
  }

  function ddcRescan() {
    if (!rescanProc.running)
      rescanProc.running = true;
  }

  function colorMode(mode) {
    detach(["device-manager", "color-mode", mode]);
  }

  // ---- warm layer ------------------------------------------------------------------
  //
  // Every one of these writes the state file through the CLI, which is what makes the
  // choice survive a relogin. The app never touches ~/.config/niri/warm-layer itself.

  function warmthEngine(engine) {
    detach(["device-manager", "warmth-engine", engine]);
    warmPoke.restart();
  }

  function warmthSet(r, g, b) {
    detach(["device-manager", "warmth-set", String(r), String(g), String(b)]);
    warmPoke.restart();
  }

  // One channel by one step, from whatever is current. The clamp mirrors the CLI's
  // bounds rather than replacing them: the gate is in the CLI, this only keeps the
  // button from sending a value that would be refused.
  function warmthNudge(channel, delta) {
    var m = (overview.warmth || {}).multipliers || {};
    var v = {
      red: parseFloat(m.red || "1"),
      green: parseFloat(m.green || "1"),
      blue: parseFloat(m.blue || "1")
    };
    v[channel] = Math.min(1, Math.max(0.05, v[channel] + delta));
    warmthSet(v.red.toFixed(4), v.green.toFixed(4), v.blue.toFixed(4));
  }

  function warmthReset() {
    detach(["device-manager", "warmth-reset"]);
    warmPoke.restart();
  }

  // The one dial: percent along the measured curve. The CLI does the channel math so
  // the exponent lives in exactly one place.
  function warmthLevel(pct) {
    detach(["device-manager", "warmth-level", String(pct)]);
    warmPoke.restart();
  }

  // Per-output: one monitor pinned to its own level while the rest follow the dial.
  function warmthLevelFor(name, pct) {
    detach(["device-manager", "warmth-level", "--output", name, String(pct)]);
    warmPoke.restart();
  }

  function warmthResetFor(name) {
    detach(["device-manager", "warmth-reset", "--output", name]);
    warmPoke.restart();
  }

  function warmthTemp(kelvin) {
    detach(["device-manager", "warmth-temp", String(kelvin)]);
    warmPoke.restart();
  }

  // A unit restart and a settings-file watch both land in well under a second, and the
  // dials should follow the screen rather than the 4s postAction tick.
  Timer {
    id: warmPoke
    interval: 900
    repeat: false
    onTriggered: if (root.started) root.refresh()
  }

  // The plug-day switch runs in a terminal so the CLI's own confirmation asks again
  // (2026-08-17_style-guide.md: the app never enforces).
  function streamOutput(target) {
    term("device-manager stream-output " + target);
  }

  function streamRestart() {
    detach(["device-manager", "stream-restart"]);
  }

  function webui() {
    detach(["device-manager", "webui"]);
  }

  // ---- sound / mic / bluetooth actions ---------------------------------------------

  function setVolume(value, id) {
    detach(["device-manager", "set-volume", String(value), "--id", String(id)]);
  }

  function setMicVolume(value, id) {
    detach(["device-manager", "set-mic-volume", String(value), "--id", String(id)]);
  }

  function muteSink(id) {
    detach(["device-manager", "mute", "--id", String(id)]);
  }

  function muteMic(id) {
    detach(["device-manager", "mic-mute", "--id", String(id)]);
  }

  function defaultSink(id) {
    detach(["device-manager", "default-sink", String(id)]);
  }

  function defaultSource(id) {
    detach(["device-manager", "default-source", String(id)]);
  }

  function mixer() {
    detach(["device-manager", "mixer"]);
  }

  // Second lane on (mirror the default sink onto one more sink) / off. The CLI holds
  // the guards (a default-sink target would double itself); pw-mon makes the result
  // land within the debounce.
  function duo(target) {
    detach(["device-manager", "duo", String(target)]);
  }

  function duoOff() {
    detach(["device-manager", "duo", "off"]);
  }

  // Re-pin a moved Sunshine capture to its own stream sink (the isolation repair).
  function streamRepin() {
    detach(["device-manager", "stream-repin"]);
  }

  function voxtypeRestart() {
    detach(["device-manager", "voxtype-restart"]);
  }

  // A TUI wants a real terminal.
  function voxtypeConfig() {
    term("device-manager voxtype-config");
  }

  function btPower(state) {
    detach(["device-manager", "bt-power", state]);
  }

  function btConnect(mac) {
    detach(["device-manager", "bt-connect", mac]);
  }

  function btDisconnect(mac) {
    detach(["device-manager", "bt-disconnect", mac]);
  }

  function btGui() {
    detach(["device-manager", "bt-gui"]);
  }

  // An action's effect lands when its command finishes, not when it launches.
  Timer {
    id: postAction
    interval: 4000
    repeat: false
    onTriggered: if (root.started) root.refresh()
  }

  // ---- health rollup ---------------------------------------------------------------

  // Per-surface health drives the card dots: "ok" | "warn" | "bad" | "off".
  // Conservative per the guide: a surface with no data is off, never a false green.
  function health(key) {
    var o = overview || {};
    switch (key) {
    case "outputs":
    case "layout": {
      var out = o.outputs;
      if (!out || !out.available)
        return "off";
      var list = out.list || [];
      for (var i = 0; i < list.length; i++) {
        // An output the config does not know (the TV case, D6) or a stream
        // connector at its no-EDID fallback (the plug missing) both want a decision.
        if (list[i].role === "unknown" || list[i].fallback)
          return "warn";
      }
      return "ok";
    }
    // The Color entry covers both layers that page owns; each card carries its own
    // dot below. Rolled up here rather than in the page so the section rollup cannot
    // read green while a card on the page reads amber.
    case "color":
      return worstOf(health("clamp"), health("warmth"));
    case "clamp": {
      var c = o.color;
      if (!c || !c.available)
        return "off";
      if (!c.moduleEnabled)
        return "off";
      // A mode file reading "off" while the module is built is the exact state
      // behind the zero-change scare (subsystems/color-management). Never green.
      if (c.effective === "off")
        return "warn";
      if (c.revive && c.revive.Result && c.revive.Result !== "success")
        return "warn";
      return "ok";
    }
    case "warmth": {
      var w = o.warmth;
      if (!w || !w.available)
        return "off";
      if (!w.moduleEnabled)
        return "off";
      // The state file asked for one engine and a different one holds the ramps.
      // On this layer that means the swap did not complete - the other client never
      // let go - and the screen is a colour nobody chose. Always worth a decision.
      if (w.requested !== w.engine)
        return "warn";
      // Ramps held by a gamma-hold nobody manages: it dies at logout and takes the
      // white with it, which is the state this layer spent a week in before the unit
      // existed. Not broken now, wrong tomorrow - exactly what amber is for.
      if (w.unmanaged)
        return "warn";
      // A warm layer deliberately off is a posture, not a degradation, same rule as
      // the Bluetooth radio. Grey, never amber.
      if (w.engine === "off")
        return "off";
      if (w.engine === "gamma-hold" && (w.unit || {}).Result && w.unit.Result !== "success")
        return "warn";
      return "ok";
    }
    case "brightness": {
      var b = o.brightness;
      if (!b || !b.available)
        return "off";
      var l = b.list || [];
      return l.some(d => d.supported) ? "ok" : "off";
    }
    case "streaming": {
      var s = o.streaming;
      if (!s || !s.available)
        return "off";
      if ((s.service || {}).ActiveState === "failed")
        return "bad";
      if (((s.session || {}).captureErrors || 0) > 0)
        return "bad";
      // Not running is the tray-quit trap: systemd correctly does not restart a
      // clean exit, so the host silently stops answering. Wants a decision.
      if ((s.service || {}).ActiveState !== "active")
        return "warn";
      return "ok";
    }
    case "sound": {
      var a = o.audio;
      if (!a)
        return "off";
      // wpctl not answering IS the session's audio being down.
      if (!a.available)
        return "bad";
      var sinks = a.sinks || [];
      if (!sinks.some(d => d.default))
        return "warn";
      // A Sunshine capture dragged off its own stream sink follows the default
      // instead: every lane then also plays to the Mac, which is the isolation
      // leak the lanes collector exists to catch. Repair is one stream-repin.
      var la = o.lanes;
      if (la && la.available && la.capture && la.capture.isolated === false)
        return "warn";
      // Muted is ok: muted is a choice.
      return "ok";
    }
    case "microphone": {
      var m = o.mic;
      var au = o.audio;
      if (!m || !m.available)
        return "off";
      // Something actively capturing wants awareness, not alarm - the same
      // semantics as the security suite's privacy surface.
      if (((m.capture || {}).mic || {}).active)
        return "warn";
      var vu = m.voxtypeUnits || [];
      if (vu.length > 0 && vu.some(u => u.active !== "active"))
        return "warn";
      if (au && au.available && !(au.sources || []).some(d => d.default))
        return "warn";
      return "ok";
    }
    case "typography": {
      var t = o.typography;
      if (!t || !t.available)
        return "off";
      // The configuration says one thing and this session shows another: a rebuild
      // landed that the session predates, so the screen is not what was asked for and
      // a relogin is the whole repair. Wants a decision, which is amber.
      var sd = t.stemDarkening || {};
      if (sd.drift)
        return "warn";
      // No aliases parsed means the local.conf shape moved under the collector, not
      // that everything is fine. Grey, never green, same rule as every other surface.
      var al = t.aliases || [];
      if (al.length === 0)
        return "off";
      // A family this configuration explicitly places landing somewhere else is the
      // fallback-ordering failure the typography record was written about: silent,
      // caused by an unrelated font install, and only ever visible by asking.
      if (al.some(x => !x.ok))
        return "warn";
      return "ok";
    }
    case "bluetooth": {
      var bt = o.bluetooth;
      if (!bt || !bt.available)
        return "off";
      // A radio deliberately off is a posture, not a degradation (expansion doc
      // D11). Amber only for a powered adapter that cannot be read.
      if (!bt.adapter)
        return "off";
      if (!bt.adapter.powered)
        return "off";
      return "ok";
    }
    }
    return "off";
  }

  readonly property var surfaces: ["outputs", "color", "typography", "brightness", "sound", "microphone", "bluetooth", "streaming"]

  readonly property var healthRank: ({
      bad: 3,
      warn: 2,
      ok: 1,
      off: 0
    })

  function worstOf(a, b) {
    return healthRank[b] > healthRank[a] ? b : a;
  }

  function worst() {
    var w = "ok";
    for (var i = 0; i < surfaces.length; i++)
      w = worstOf(w, health(surfaces[i]));
    return w;
  }

  // ---- lookups the pages share -----------------------------------------------------

  // Sorted, always: niri's outputs object carries no stable key order, so raw collector
  // order can differ on every poll and the cards visibly reshuffle (the same unstable-
  // model-order bug the Noctalia switcher had). Primary first, parking last, name as the
  // tiebreak. The collector sorts too from the next rebuild; this keeps sessions on the
  // older CLI stable as well.
  function outputList() {
    var l = (((overview.outputs || {}).list) || []).slice();
    var rank = { primary: 0, stream: 1, unknown: 2, parking: 3 };
    l.sort(function (a, b) {
      var ra = rank[a.role] !== undefined ? rank[a.role] : 2;
      var rb = rank[b.role] !== undefined ? rank[b.role] : 2;
      return ra !== rb ? ra - rb : (a.name < b.name ? -1 : a.name > b.name ? 1 : 0);
    });
    return l;
  }

  function outputByName(name) {
    var l = outputList();
    for (var i = 0; i < l.length; i++)
      if (l[i].name === name)
        return l[i];
    return null;
  }

  function fmtMode(o) {
    if (!o || !o.mode)
      return "no mode";
    return o.mode.width + "x" + o.mode.height + " @ " + Math.round(o.mode.refresh) + " Hz";
  }

  function fmtLogical(o) {
    if (!o || !o.logical)
      return "?";
    return o.logical.width + "x" + o.logical.height + " at " + o.logical.x + "," + o.logical.y + " (scale " + o.logical.scale + ")";
  }
}
