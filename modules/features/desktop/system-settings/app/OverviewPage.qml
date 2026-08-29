// The global overview: one health row per section, read from the aggregator rollup
// rather than the section stores, so glancing here starts no collectors. A section
// the rollup has no data for renders off and says not collected — never a guess.
import QtQuick
import qs

Flickable {
  id: flick
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  contentHeight: col.implicitHeight + Theme.pad

  // Each row's target is the section's first page key; sections not yet migrated
  // fall back in the shell, which is acceptable during the build-out.
  readonly property var rows: [
    { key: "security", label: "Security", target: "security:overview" },
    { key: "storage", label: "Storage", target: "storage:overview" },
    { key: "nixos", label: "NixOS", target: "nixos:overview" },
    { key: "devices", label: "Devices", target: "devices:overview" },
    { key: "workspaces", label: "Workspaces", target: "workspaces:layouts" }
  ]

  function sec(key) {
    var s = (OverviewStore.bar && OverviewStore.bar.sections) ? OverviewStore.bar.sections : {};
    return s[key] || {};
  }

  // Only the four known states pass through; anything else, including no data at
  // all, is off. Never a false green.
  function phase(key) {
    var p = String(sec(key).phase || "");
    return (p === "ok" || p === "warn" || p === "bad") ? p : "off";
  }

  function summary(key) {
    var s = String(sec(key).summary || "");
    return s !== "" ? s : "off / not collected";
  }

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "System Settings"
      info: "app"

      Text {
        width: parent.width
        text: "Every section below is a face over its own command-line tool. This page reads one cheap rollup; a section's own collectors start the first time you open it."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }

      Text {
        width: parent.width
        visible: OverviewStore.stale
        text: "The rollup has not answered for over two minutes; these rows may be behind."
        color: Theme.warn
        font.pointSize: Theme.fontS
        wrapMode: Text.WordWrap
      }
    }

    Repeater {
      model: flick.rows

      delegate: Card {
        required property var modelData
        width: col.width
        title: modelData.label
        dotState: flick.phase(modelData.key)
        info: "overview.sections"

        Text {
          width: parent.width
          text: flick.summary(modelData.key)
          color: flick.phase(modelData.key) === "off" ? Theme.subtext : Theme.text
          font.pointSize: Theme.fontM
          wrapMode: Text.WordWrap
        }

        AButton {
          label: "Open"
          onClicked: Nav.current = modelData.target
        }
      }
    }
  }
}
