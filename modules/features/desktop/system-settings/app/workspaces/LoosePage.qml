// Lanes belonging to no workspace — usually another monitor's strips. They
// drag (dropping one on a sidebar workspace adopts it); nothing drops here, because
// "loose" is not a destination anyone means.
import QtQuick
import qs
import qs.workspaces

Flickable {
  id: page
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  contentHeight: col.implicitHeight + Theme.pad

  readonly property int stripHeight: {
    var n = Math.max(1, WorkspaceStore.loose.length);
    return Math.max(110, Math.min(440, (height - 90 - n * 66) / n));
  }

  Column {
    id: col
    width: parent.width
    spacing: Theme.padS

    Row {
      spacing: Theme.padS

      Text {
        text: "Not in a workspace"
        color: Theme.text
        font.pointSize: Theme.fontXL
        font.bold: true
        anchors.verticalCenter: parent.verticalCenter
      }

      InfoDot {
        topic: "workspace"
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    Text {
      text: "Lanes outside the workspace system — another monitor's strips, mostly. Drag one onto a workspace in the sidebar to adopt it."
      color: Theme.disabledText
      font.pointSize: Theme.fontS
      width: col.width
      wrapMode: Text.Wrap
    }

    Repeater {
      model: WorkspaceStore.loose

      delegate: LaneMap {
        required property var modelData
        required property int index
        lane: modelData
        desktopLabel: ""
        width: col.width
        stripHeight: page.stripHeight
        showLaneHelp: index === 0
      }
    }
  }
}
