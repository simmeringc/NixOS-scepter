// Display Manager data store: the single owner of the display snapshot. The app is a
// face, not a brain: everything here is a read of `display-manager <section> --json`
// or a spawn of the same commands a terminal user would type, with every gate
// enforced by the CLI.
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
//                 NEVER on a timer.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
  id: root

  // The merged snapshot. Partial refreshes MERGE into this (the CLI omits sections it
  // was not asked for), so the DDC read never blanks the cheap pages.
  property var overview: ({})
  property double lastRefresh: 0
  property double lastFullRefresh: 0
  property string lastError: ""
  readonly property bool refreshing: fullProc.running || ddcProc.running

  function mergeSnapshot(txt) {
    var j;
    try {
      j = JSON.parse(txt);
    } catch (e) {
      lastError = "could not parse display-manager output";
      return;
    }
    if (!j || typeof j !== "object") {
      lastError = "empty snapshot from display-manager";
      return;
    }
    // Reassign a NEW object: mutating in place would not re-evaluate bindings.
    var merged = {};
    for (var k in overview)
      merged[k] = overview[k];
    for (var n in j)
      merged[n] = j[n];
    overview = merged;
    lastRefresh = Date.now();
    lastError = "";
  }

  Process {
    id: fullProc
    command: ["display-manager", "overview", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        root.mergeSnapshot(this.text);
        root.lastFullRefresh = Date.now();
      }
    }
    onExited: (code, status) => {
      if (code !== 0)
        root.lastError = "display-manager overview exited " + code;
    }
  }

  // DDC alone, merged into the same snapshot under its own key.
  Process {
    id: ddcProc
    command: ["display-manager", "overview", "--json", "--only", "brightness"]
    stdout: StdioCollector {
      onStreamFinished: root.mergeSnapshot(this.text)
    }
  }

  function refresh() {
    if (!fullProc.running)
      fullProc.running = true;
  }

  // The Brightness page calls this on open and Store calls it after a set. Nothing
  // else does, and no timer ever will (the design doc's D2 cost note).
  function refreshDdc() {
    if (!ddcProc.running)
      ddcProc.running = true;
  }

  // ---- event-driven triggers -------------------------------------------------------

  // DRM hotplug: a connector changing state is a udev event on the drm subsystem.
  // Debounced because one physical plug generates a small burst.
  Process {
    id: drmMonitor
    running: true
    command: ["sh", "-c", "exec stdbuf -oL udevadm monitor -u -s drm 2>/dev/null"]
    stdout: SplitParser {
      onRead: () => drmPoke.restart()
    }
  }

  Timer {
    id: drmPoke
    interval: 800
    repeat: false
    onTriggered: root.refresh()
  }

  // Sunshine's log as the streaming change notification. -n0 so history is not
  // replayed; -F survives the log being rotated or the service recreating it.
  Process {
    id: sunshineMonitor
    running: true
    command: ["sh", "-c", "exec tail -F -n0 \"$HOME/.config/sunshine/sunshine.log\" 2>/dev/null"]
    stdout: SplitParser {
      onRead: () => streamPoke.restart()
    }
  }

  Timer {
    id: streamPoke
    interval: 1000
    repeat: false
    onTriggered: root.refresh()
  }

  // Follower revival is CAPPED (2026-08-17_style-guide.md: bound every retry). If udevadm cannot
  // listen on this machine, an unconditional revive would respawn it every tick
  // forever - the exact unbounded-execve shape Disk Manager's bar capsule was caught
  // in. A healthy follower stays running and never spends the budget; one that dies
  // 30 times is broken, not slow, and the 10s poll below covers what it watched.
  property int drmRevives: 0
  property int logRevives: 0

  // The safety net, not the mechanism: catches silent state (a niri msg from a shell
  // moving an output, a service dying without logging) and revives dead followers.
  Timer {
    interval: 10000
    repeat: true
    running: true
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
      root.refresh();
      // Watchdog: every refresh path guards on `running`, so a wedged collector
      // would freeze the window silently without this.
      if (root.lastFullRefresh > 0 && Date.now() - root.lastFullRefresh > 120000)
        root.lastError = "no snapshot in 2 minutes (a collector may be stuck)";
    }
  }

  Component.onCompleted: refresh()

  // ---- actions ---------------------------------------------------------------------

  function term(cmd) {
    Quickshell.execDetached(["ghostty", "-e", "sh", "-c", cmd + "; ec=$?; echo; printf 'display-manager exited %s, press enter to close' \"$ec\"; read -r _"]);
    postAction.restart();
  }

  function detach(argv) {
    Quickshell.execDetached(argv);
    postAction.restart();
  }

  // Placement: session-temporary niri moves, safe to fire directly (a bad value
  // cannot outlive a niri restart, and each has a confirm modal in front of it).
  function place(name, x, y) {
    detach(["display-manager", "place", name, String(x), String(y)]);
  }

  function snap(name) {
    detach(["display-manager", "snap", name]);
  }

  function park(name) {
    detach(["display-manager", "park", name]);
  }

  function setBrightness(value, output) {
    detach(["display-manager", "set-brightness", String(value), "--output", output]);
    ddcAfterSet.restart();
  }

  function setContrast(value, output) {
    detach(["display-manager", "set-contrast", String(value), "--output", output]);
    ddcAfterSet.restart();
  }

  // The panel commits a DDC write near-instantly; one delayed read confirms it took.
  Timer {
    id: ddcAfterSet
    interval: 1500
    repeat: false
    onTriggered: root.refreshDdc()
  }

  function colorMode(mode) {
    detach(["display-manager", "color-mode", mode]);
  }

  // The plug-day switch runs in a terminal so the CLI's own confirmation asks again
  // (2026-08-17_style-guide.md: the app never enforces).
  function streamOutput(target) {
    term("display-manager stream-output " + target);
  }

  function streamRestart() {
    detach(["display-manager", "stream-restart"]);
  }

  function webui() {
    detach(["display-manager", "webui"]);
  }

  // An action's effect lands when its command finishes, not when it launches.
  Timer {
    id: postAction
    interval: 4000
    repeat: false
    onTriggered: root.refresh()
  }

  // ---- health rollup ---------------------------------------------------------------

  // Per-surface health drives the sidebar dots: "ok" | "warn" | "bad" | "off".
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
    case "color": {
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
    }
    return "off";
  }

  readonly property var surfaces: ["outputs", "color", "brightness", "streaming"]

  function worst() {
    var rank = {
      bad: 3,
      warn: 2,
      ok: 1,
      off: 0
    };
    var w = "ok";
    for (var i = 0; i < surfaces.length; i++) {
      var h = health(surfaces[i]);
      if (rank[h] > rank[w])
        w = h;
    }
    return w;
  }

  // ---- lookups the pages share -----------------------------------------------------

  function outputList() {
    return ((overview.outputs || {}).list) || [];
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
