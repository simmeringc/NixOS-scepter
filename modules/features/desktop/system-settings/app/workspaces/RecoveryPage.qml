// One offline display's retired workspace set, waiting in the recovery area. The
// entries are WORKSPACES by name — the whole point of the recovery model — each with
// its surviving lane and window counts and its verbs: Restore lifts it back onto the
// display it came from (once that display is connected again), "To main display"
// lifts it into the primary set from anywhere. The header's Restore all brings the
// whole set back at once. Everything routes through `wslayout recover ...`, the same
// ok/busy/refused contract as every other verb.
import QtQuick
import qs
import qs.workspaces

Item {
  id: root

  readonly property string recKey: WorkspacesNav.local.indexOf("recovery:") === 0 ? WorkspacesNav.local.slice(9) : ""

  readonly property var group: {
    for (var i = 0; i < WorkspaceStore.recovery.length; i++) {
      if (String(WorkspaceStore.recovery[i].recKey) === recKey)
        return WorkspaceStore.recovery[i];
    }
    return null;
  }
  readonly property string device: group !== null ? String(group.device || group.fromKey) : ""
  readonly property string fromKey: group !== null ? String(group.fromKey || "") : ""
  readonly property var workspaces: group !== null && group.workspaces ? group.workspaces : []
  // Whether the display the set came from is connected right now, read off the
  // model's own outputs list.
  readonly property bool present: {
    if (group === null)
      return false;
    const outs = WorkspaceStore.model && WorkspaceStore.model.outputs ? WorkspaceStore.model.outputs : [];
    for (var i = 0; i < outs.length; i++) {
      if (String(outs[i].name) === fromKey)
        return true;
    }
    return false;
  }

  Text {
    visible: root.group === null
    anchors.centerIn: parent
    text: WorkspaceStore.ready ? "This recovery group is gone — its workspaces were restored or emptied." : "reading layout…"
    color: Theme.disabledText
    font.pointSize: Theme.fontM
  }

  Flickable {
    anchors.fill: parent
    visible: root.group !== null
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentHeight: col.implicitHeight + Theme.pad

    Column {
      id: col
      width: parent.width
      spacing: Theme.padS

      Item {
        width: col.width
        height: Math.max(titleText.implicitHeight, 34) + Theme.padS

        Row {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          spacing: Theme.padS

          Text {
            id: titleText
            text: "In recovery from " + root.device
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

        AButton {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          visible: root.present
          label: "Restore all"
          accent: true
          enabled_: !WorkspaceStore.busy
          onClicked: WorkspaceStore.recoverRestoreAll(root.recKey, root.fromKey, "Restored " + root.workspaces.length + (root.workspaces.length === 1 ? " workspace to " : " workspaces to ") + root.device)
        }
      }

      Text {
        text: root.present ? (root.device + " is connected — restore puts these workspaces back on it.") : (root.device + " is not connected. Restore waits for it; \"To main display\" lifts a workspace into the primary set now.")
        color: Theme.disabledText
        font.pointSize: Theme.fontS
        width: col.width
        wrapMode: Text.Wrap
      }

      Item {
        width: 1
        height: Theme.padS
      }

      Repeater {
        model: root.workspaces

        delegate: Rectangle {
          id: entryRow

          required property var modelData

          readonly property string label: String(modelData.label || "")
          readonly property string entryName: String(modelData.name || "")
          readonly property int winCount: modelData.winCount || 0

          width: col.width
          height: 30
          radius: Theme.radius - 4
          color: entryHover.hovered ? Qt.rgba(Theme.card.r, Theme.card.g, Theme.card.b, 0.5) : "transparent"

          HoverHandler {
            id: entryHover
          }

          Text {
            anchors.left: parent.left
            anchors.leftMargin: 10
            anchors.right: entryActions.left
            anchors.rightMargin: Theme.padS
            anchors.verticalCenter: parent.verticalCenter
            // Pill-style index mode: "3 - Trading", "1 - Workspace" for an unnamed
            // one (the model's name field is the prose form, folded back to the word).
            text: entryRow.label + " - " + (entryRow.entryName === "Workspace " + entryRow.label ? "Workspace" : entryRow.entryName)
              + "  ·  " + entryRow.winCount + (entryRow.winCount === 1 ? " window" : " windows")
            color: Theme.text
            font.pointSize: Theme.fontM
            elide: Text.ElideRight
          }

          Row {
            id: entryActions
            anchors.right: parent.right
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            AButton {
              visible: root.present
              label: "Restore"
              enabled_: !WorkspaceStore.busy
              onClicked: WorkspaceStore.recoverWorkspace(root.recKey, entryRow.label, root.fromKey, "Restored " + entryRow.entryName + " to " + root.device)
            }

            AButton {
              label: "To main display"
              enabled_: !WorkspaceStore.busy
              onClicked: WorkspaceStore.recoverWorkspace(root.recKey, entryRow.label, "primary", "Recovered " + entryRow.entryName + " onto the main display")
            }
          }
        }
      }

      Text {
        visible: root.workspaces.length === 0
        text: "Nothing left in this group — its record retires on the next pass."
        color: Theme.disabledText
        font.pointSize: Theme.fontS
        width: col.width
        wrapMode: Text.Wrap
      }
    }
  }
}
