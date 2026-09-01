// One workspace in the sidebar: the grip that reorders it, the name that selects
// its page, the gold dot that says it is on screen, and a drop target — dropping
// a lane or a window on the entry sends it to this workspace without leaving
// the page you are on, which is what makes one-desktop-per-page workable.
// pageKey is the LOCAL, unprefixed key; WorkspacesNav carries the section prefix.
import QtQuick
import qs
import qs.workspaces

Rectangle {
  id: root

  property var desk: ({})
  // Which display's set this entry belongs to ("" = primary); page keys and verbs
  // qualify with it.
  property string setKey: ""

  readonly property string label: desk && desk.label ? String(desk.label) : ""
  readonly property string pageKey: "desktop:" + label + (setKey !== "" ? "@" + setKey : "")
  readonly property bool selected: WorkspacesNav.local === pageKey
  readonly property bool isActive: desk && desk.active === true
  readonly property int laneCount: desk && desk.lanes ? desk.lanes.length : 0
  readonly property int position: desk && desk.position ? desk.position : -1

  // 30, the one sidebar row height — workspace entries, nav rows and layout entries
  // share it so the rail reads as one rhythm.
  height: 30
  radius: Theme.radius - 4
  // A drag the drop below will act on. A workspace grip from THIS set hovering
  // an entry is nothing (the gaps carry reorder), so it must not light the row
  // as if a drop did something.
  readonly property bool dropLive: drop.containsDrag && !(DragController.kind === "desktop" && String((DragController.payload || ({})).set || "") === root.setKey)
  color: dropLive ? Theme.selection : (selected ? Theme.selection : (entryMouse.containsMouse ? Qt.rgba(Theme.card.r, Theme.card.g, Theme.card.b, 0.5) : "transparent"))
  border.color: dropLive ? Theme.accent : "transparent"
  border.width: dropLive ? 1 : 0

  // The suite's current-page mark: an accent bar on the left edge.
  Rectangle {
    visible: root.selected
    anchors.left: parent.left
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.topMargin: 6
    anchors.bottomMargin: 6
    width: 3
    radius: 1.5
    color: Theme.accent
  }

  Row {
    anchors.fill: parent
    anchors.leftMargin: 10
    anchors.rightMargin: 8
    spacing: Theme.padS

    DragHandle {
      kind: "desktop"
      enabled_: root.position > 0 && !WorkspaceStore.busy
      payload: ({
                  "position": root.position,
                  "label": root.label,
                  "set": root.setKey,
                  // For the cross-display drop's notice sentence; the verbs
                  // address by position + set, never by these. `active` picks the
                  // tense: an on-screen move completes AFTER the switch away, so
                  // its notice must not claim the move already happened.
                  "display": root.desk ? String(root.desk.display || root.label) : root.label,
                  "active": root.isActive
                })
      dragLabel: root.desk ? String(root.desk.display || "") : ""
      anchors.verticalCenter: parent.verticalCenter
    }

    Text {
      text: root.desk ? String(root.desk.display || "") : ""
      color: root.selected ? Theme.text : Theme.subtext
      font.pointSize: Theme.fontM
      font.bold: root.selected
      elide: Text.ElideRight
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width - 14 - Theme.padS * 3 - right.width
    }

    Row {
      id: right
      spacing: 6
      anchors.verticalCenter: parent.verticalCenter

      Text {
        text: root.laneCount > 0 ? String(root.laneCount) : ""
        color: Theme.disabledText
        font.pointSize: Theme.fontS - 1
        anchors.verticalCenter: parent.verticalCenter
      }

      Rectangle {
        visible: root.desk && root.desk.urgent === true
        width: 7
        height: 7
        radius: 3.5
        color: Theme.error
        anchors.verticalCenter: parent.verticalCenter
      }

      // On screen right now. Gold, matching the bar pills' active tone.
      Rectangle {
        visible: root.isActive
        width: 7
        height: 7
        radius: 3.5
        color: Theme.accent
        anchors.verticalCenter: parent.verticalCenter
      }
    }
  }

  MouseArea {
    id: entryMouse
    anchors.fill: parent
    anchors.leftMargin: 10 + 14 + Theme.padS // the grip keeps its own gesture
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: WorkspacesNav.setLocal(root.pageKey)
  }

  // Send-to-this-desktop by drop, without visiting its page. Same-desktop drops
  // are ignored here; the page's own gaps carry positions. A workspace grip from
  // ANOTHER display's section is a move to this display (end-landing, like the
  // gaps and the + row): the entries are the biggest targets in a section, and
  // a drop on one must not go silent.
  DropArea {
    id: drop
    anchors.fill: parent
    keys: ["window", "lane", "desktop"]
    enabled: !WorkspaceStore.busy

    onDropped: {
      const p = DragController.payload;
      // The D5 qualification rule: name the device when the target is not primary.
      const disp = (root.desk ? String(root.desk.display || root.label) : root.label) + (root.setKey !== "" ? " on " + root.setKey : "");
      if (DragController.kind === "window" && p && p.id !== undefined && p.id !== -1)
        WorkspaceStore.sendWindow(p.id, root.label, "Sent " + (p.app || "the window") + " to " + disp, root.setKey);
      else if (DragController.kind === "lane" && p && p.name && !(String(p.desktop) === root.label && String(p.set || "") === root.setKey))
        WorkspaceStore.moveLane(p.name, root.label, null, "Moved the lane to " + disp, root.setKey);
      else if (DragController.kind === "desktop" && p && p.position !== undefined && String(p.set || "") !== root.setKey)
        WorkspaceStore.moveDesktopTo(p.position, String(p.set || ""), root.setKey, (p.active ? "Moving " : "Moved ") + (p.display || ("workspace " + p.label)) + " to the end of this display's list");
    }
  }
}
