// One saved layout in the rail: name, what it holds, the mini-map, and the four
// verbs. Restore and Delete sit behind confirmations (Restore launches programs;
// Delete is the one destructive act here); Preview costs nothing and opens the
// plan modal; Place is Restore that never launches anything.
import QtQuick
import qs
import qs.workspaces

Rectangle {
  id: root

  property var preset: ({})

  readonly property string name: preset && preset.preset ? String(preset.preset) : ""
  readonly property bool foreignHost: {
    if (!preset || !preset.host || String(preset.host) === "")
      return false;
    return WorkspaceStore.model && WorkspaceStore.model.host ? String(preset.host) !== String(WorkspaceStore.model.host) : false;
  }

  width: parent ? parent.width : 0
  implicitHeight: entry.implicitHeight + Theme.padS * 2
  radius: Theme.radius
  color: Theme.card
  border.color: Theme.outline
  border.width: 1

  Column {
    id: entry
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.margins: Theme.padS
    spacing: 4

    Row {
      width: parent.width
      spacing: Theme.padS

      Text {
        text: root.name
        color: Theme.text
        font.pointSize: Theme.fontM
        font.bold: true
        elide: Text.ElideRight
        width: parent.width - (hostChip.visible ? hostChip.width + Theme.padS : 0)
      }

      Rectangle {
        id: hostChip
        visible: root.foreignHost
        implicitWidth: hostText.implicitWidth + 10
        implicitHeight: hostText.implicitHeight + 4
        radius: 4
        color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.18)
        anchors.verticalCenter: parent.verticalCenter

        Text {
          id: hostText
          anchors.centerIn: parent
          text: "from " + (root.preset ? String(root.preset.host || "") : "")
          color: Theme.warn
          font.pointSize: Theme.fontS - 1
        }
      }
    }

    Text {
      // Same nouns and same order as the header: lanes, then windows. "all"
      // is the scope word `capture --all` writes, so it is spelled out.
      text: {
        var p = root.preset || {};
        var l = p.lanes || 0;
        var w = p.windows || 0;
        return l + (l === 1 ? " lane · " : " lanes · ")
          + w + (w === 1 ? " window" : " windows")
          + "  ·  " + (p.scope === "all" ? "every workspace" : "workspace " + p.scope);
      }
      color: Theme.subtext
      font.pointSize: Theme.fontS
      width: parent.width
      elide: Text.ElideRight
    }

    MiniMap {
      shape: root.preset && root.preset.shape ? root.preset.shape : ({})
    }

    Text {
      text: String(root.preset ? root.preset.saved || "" : "").slice(0, 16).replace("T", " ")
      color: Theme.disabledText
      font.pointSize: Theme.fontS - 1
    }

    Flow {
      width: parent.width
      spacing: Theme.padS

      AButton {
        label: "Restore"
        accent: true
        enabled_: !WorkspaceStore.busy
        onClicked: Modals.confirm({
                                    title: "Restore \"" + root.name + "\"?",
                                    body: "Windows already open are moved into place; anything missing is launched with the command recorded when this layout was saved.",
                                    detail: root.foreignHost ? "Saved on " + root.preset.host + " — displays and lane names may not match this machine." : "",
                                    actionLabel: "Restore",
                                    run: function () {
                                      WorkspaceStore.restore(root.name);
                                    }
                                  })
      }

      AButton {
        label: "Preview"
        enabled_: !WorkspaceStore.busy
        onClicked: WorkspaceStore.plan(root.name)
      }

      AButton {
        label: "Place"
        enabled_: !WorkspaceStore.busy
        onClicked: Modals.confirm({
                                    title: "Place \"" + root.name + "\"?",
                                    body: "Only what is already open is moved into place. Nothing is launched.",
                                    actionLabel: "Place",
                                    run: function () {
                                      WorkspaceStore.restorePlace(root.name);
                                    }
                                  })
      }

      AButton {
        label: "Delete"
        danger: true
        enabled_: !WorkspaceStore.busy
        onClicked: Modals.confirm({
                                    title: "Delete \"" + root.name + "\"?",
                                    body: "Removes the saved layout file from the repo working tree. If it was committed, git still has it; if not, it is gone.",
                                    actionLabel: "Delete",
                                    danger: true,
                                    run: function () {
                                      WorkspaceStore.remove(root.name);
                                    }
                                  })
      }
    }
  }
}
