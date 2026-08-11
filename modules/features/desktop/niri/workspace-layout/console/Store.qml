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

  // How many strips the page will draw. Used to divide the available height between
  // them, so the map fills the window instead of sitting in a band at the top.
  readonly property int laneCount: {
    var n = loose.length;
    for (var i = 0; i < desktops.length; i++)
      n += (desktops[i].lanes || []).length;
    return n;
  }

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

  // Renaming a DESKTOP goes through the desktops plugin, never `niri msg`: desktop
  // names are that plugin's own state, not a compositor property, and it owns the
  // bookkeeping. `position` is the 1-based index the plugin's IPC expects, computed in
  // the model from its dynamicDesktops order so nothing here has to guess it.
  //
  // There is deliberately no workspace rename. The plugin's renameLane IPC takes no
  // name and opens its own inline editor on the bar, and a raw `niri msg
  // set-workspace-name` on a desk:*-shaped workspace would reclassify it and strand it
  // on the hidden output. Renaming a workspace stays a right-click on its bar pill,
  // which is what the "workspace" info topic says.
  Process {
    id: renamer
    running: false
    onExited: root.refresh()
  }

  function renameDesktop(position, name) {
    if (position === null || position === undefined)
      return;
    renamer.command = ["noctalia-shell", "ipc", "call", "plugin:sc-niri-desktops", "renameDesktop", String(position), String(name)];
    renamer.running = true;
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
