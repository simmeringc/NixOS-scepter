// All console state. Every read goes through `wslayout show --json` and every write
// through the same CLI, so the window has no model of its own to drift out of sync:
// what it draws is exactly what `wslayout show` prints in a terminal.
//
// Refresh is event-driven with a slow safety net, the same shape the privacy dot uses
// for PipeWire. `niri msg event-stream` emits on every layout change, so a window
// moving redraws this within the debounce rather than on the next tick; the 10s timer
// exists only for the case where the stream died and nobody noticed.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
  id: root

  // The live model, shape per `wslayout show --json`.
  property var model: ({})
  property var presets: []
  property bool ready: false
  // Last CLI action's output, shown in the footer. Cleared on the next refresh.
  property string notice: ""
  property bool busy: false

  readonly property var desktops: (model && model.desktops) ? model.desktops : []
  readonly property var loose: (model && model.loose) ? model.loose : []
  readonly property var stats: (model && model.stats) ? model.stats : ({
      lanes: 0,
      windows: 0,
      parked: 0
    })

  function refresh() {
    if (!reader.running)
      reader.running = true;
    if (!lister.running)
      lister.running = true;
  }

  Process {
    id: reader
    command: ["wslayout", "show", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.model = JSON.parse(this.text);
          root.ready = true;
        } catch (e)
        // A half-written read is not worth blanking the window over; keep the last
        // good model and try again on the next tick.
        {}
      }
    }
  }

  Process {
    id: lister
    command: ["wslayout", "list", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.presets = JSON.parse(this.text);
        } catch (e) {
          root.presets = [];
        }
      }
    }
  }

  // ---- actions. Each runs the CLI and refreshes when it exits. ----

  Process {
    id: runner
    running: false
    stdout: StdioCollector {
      onStreamFinished: root.notice = this.text.trim()
    }
    onExited: {
      root.busy = false;
      root.refresh();
    }
  }

  function run(args) {
    if (busy)
      return;
    busy = true;
    notice = "";
    runner.command = ["wslayout"].concat(args);
    runner.running = true;
  }

  function capture(name, scope) {
    // scope: "" for the active desktop, "all", or a desktop label.
    var a = ["capture", name];
    if (scope === "all")
      a.push("--all");
    else if (scope && scope !== "")
      a = a.concat(["--desktop", scope]);
    run(a);
  }

  function restore(name) {
    run(["restore", name]);
  }

  function remove(name) {
    run(["delete", name]);
  }

  // Focus a window by id. Not a CLI verb: it is one action with no state behind it,
  // and routing it through wslayout would buy nothing over saying it directly.
  Process {
    id: focuser
    running: false
  }

  function focusWindow(id) {
    focuser.command = ["niri", "msg", "action", "focus-window", "--id", String(id)];
    focuser.running = true;
  }

  Process {
    id: focusWs
    running: false
  }

  function focusLane(ref) {
    focusWs.command = ["niri", "msg", "action", "focus-workspace", String(ref)];
    focusWs.running = true;
  }

  // ---- refresh triggers ----

  Timer {
    id: debounce
    interval: 120
    repeat: false
    onTriggered: root.refresh()
  }

  // Layout events arrive in bursts (every move fires several), so collapse them.
  Process {
    id: events
    running: true
    command: ["sh", "-c", "exec niri msg event-stream"]
    stdout: SplitParser {
      onRead: () => debounce.restart()
    }
  }

  Timer {
    interval: 10000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: {
      if (!events.running)
        events.running = true;
      root.refresh();
    }
  }
}
