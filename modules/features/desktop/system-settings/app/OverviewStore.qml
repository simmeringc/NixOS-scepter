// The global Overview's data: one cheap read of the aggregator CLI's rollup, never the
// section stores, so glancing at the Overview starts no collectors. Degrades honestly:
// a missing CLI, a failed spawn or bad output leaves the model empty and the page says
// not collected — never a fake green. Retries only on the slow tick, so a broken
// aggregator costs one spawn per 30 seconds, not a loop.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
  id: root

  // Lazy-start contract shared by every section store: nothing runs until the shell
  // calls start() on first navigation. Idempotent, so callers never have to check.
  property bool started: false
  property double startedAt: 0

  // The parsed rollup from `system-settings barstate --json`: a top-level `state`
  // (bad > warn > off > ok, so no data can never read green) and a `sections` map
  // keyed security/storage/nixos/devices/workspaces, each carrying `phase`
  // (ok/warn/bad/off) and a one-line `summary` written by that section's CLI.
  // Empty object until a read succeeds; the page renders empties as off.
  property var bar: ({})

  // When the last successful read landed (ms epoch), and whether the picture has gone
  // stale: nothing read for over two minutes after starting. Stale is a sentence in
  // the sidebar, not a blank pane — the last good rollup stays visible.
  property double lastRead: 0
  property bool stale: false

  function start() {
    if (started)
      return;
    started = true;
    startedAt = Date.now();
    refresh();
  }

  function refresh() {
    // Guard on running: a wedged aggregator must not stack spawns. The next tick
    // retries; the watchdog below is what reports the silence.
    if (proc.running)
      return;
    proc.running = true;
  }

  Process {
    id: proc
    command: ["system-settings", "barstate", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        // Parse failure or empty output changes nothing: bar keeps its last honest
        // value (the empty object, on a cold start) and the stale watchdog ages out
        // a wedge. Reassign wholesale, never mutate: mutation does not re-evaluate
        // bindings.
        var t = String(this.text || "").trim();
        if (t === "")
          return;
        try {
          var parsed = JSON.parse(t);
          if (parsed && typeof parsed === "object") {
            root.bar = parsed;
            root.lastRead = Date.now();
            root.stale = false;
          }
        } catch (e) {}
      }
    }
  }

  Timer {
    interval: 30 * 1000
    repeat: true
    running: root.started
    onTriggered: {
      var since = Date.now() - (root.lastRead > 0 ? root.lastRead : root.startedAt);
      root.stale = since > 120 * 1000;
      root.refresh();
    }
  }
}
