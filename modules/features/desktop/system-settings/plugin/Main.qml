// sc-system-settings: the one bar signal for the whole System Settings surface
// (subsystems/system-settings/). A 60s poll of `system-settings barstate --json` — the
// same worst-of roll-up the window's Overview reads, computed by the domain CLIs, never
// here. The gear replaced the seven per-app pills; the tooltip spells out each section so
// the glance the pills used to give survives in hover form. Rank comes from the CLI:
// bad > warn > off > ok, so a section with no data can never read healthy.
import QtQuick
import Quickshell
import Quickshell.Io

Item {
  id: root
  property var pluginApi: null

  // The parsed roll-up. state is ok/warn/bad/off; sections carries one
  // {phase, summary} per section key. Empty until the first read lands, which
  // renders as off: never a false green.
  property string state_: "off"
  property var sections: ({})
  property bool probed: false

  readonly property var sectionOrder: ["security", "storage", "nixos", "devices", "workspaces"]
  readonly property var sectionLabels: ({
      security: "Security",
      storage: "Storage",
      nixos: "NixOS",
      devices: "Devices",
      workspaces: "Workspaces"
    })

  // Tooltip: one line per section, worst first would reorder on every read, so the
  // stable window order is used instead and color carries the urgency in the bar.
  readonly property string detail: {
    if (!probed)
      return "reading the roll-up\nclick to open System Settings";
    var lines = [];
    for (var i = 0; i < sectionOrder.length; i++) {
      var k = sectionOrder[i];
      var s = sections[k];
      if (s === undefined)
        continue;
      var mark = s.phase === "bad" ? "!! " : s.phase === "warn" ? "! " : "";
      lines.push(mark + sectionLabels[k] + " · " + (s.summary || s.phase));
    }
    lines.push("click to open System Settings");
    return lines.join("\n");
  }

  function openApp() {
    Quickshell.execDetached(["system-settings", "gui"]);
  }

  Process {
    id: probe
    running: false
    command: ["system-settings", "barstate", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        var parsed = null;
        try {
          parsed = JSON.parse(this.text);
        } catch (e) {
          parsed = null;
        }
        if (parsed === null || typeof parsed !== "object") {
          root.state_ = "off";
          root.sections = ({});
          return;
        }
        root.probed = true;
        root.state_ = String(parsed.state || "off");
        root.sections = parsed.sections || ({});
      }
    }
  }

  Timer {
    interval: 60000
    running: true
    repeat: true
    onTriggered: {
      if (!probe.running)
        probe.running = true;
    }
  }

  Component.onCompleted: probe.running = true
}
