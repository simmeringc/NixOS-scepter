// One desktop in the sidebar: the grip that reorders it, the name that selects
// its page, the gold dot that says it is on screen, and a drop target — dropping
// a workspace or a window on the entry sends it to this desktop without leaving
// the page you are on, which is what makes one-desktop-per-page workable.
import QtQuick
import qs

Rectangle {
  id: root

  property var desk: ({})

  readonly property string label: desk && desk.label ? String(desk.label) : ""
  readonly property string pageKey: "desktop:" + label
  readonly property bool selected: Nav.current === pageKey
  readonly property bool isActive: desk && desk.active === true
  readonly property int laneCount: desk && desk.lanes ? desk.lanes.length : 0
  readonly property int position: desk && desk.position ? desk.position : -1

  // 30, the one sidebar row height — desktop entries, nav rows and layout entries
  // share it so the rail reads as one rhythm.
  height: 30
  radius: Theme.radius - 4
  color: drop.containsDrag ? Theme.selection : (selected ? Theme.selection : (entryMouse.containsMouse ? Qt.rgba(Theme.card.r, Theme.card.g, Theme.card.b, 0.5) : "transparent"))
  border.color: drop.containsDrag ? Theme.accent : "transparent"
  border.width: drop.containsDrag ? 1 : 0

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
      enabled_: root.position > 0 && !Store.busy
      payload: ({
                  "position": root.position,
                  "label": root.label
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
    onClicked: Nav.current = root.pageKey
  }

  // Send-to-this-desktop by drop, without visiting its page. Same-desktop drops
  // are ignored here; the page's own gaps carry positions.
  DropArea {
    id: drop
    anchors.fill: parent
    keys: ["window", "lane"]
    enabled: !Store.busy

    onDropped: {
      const p = DragController.payload;
      const disp = root.desk ? String(root.desk.display || root.label) : root.label;
      if (DragController.kind === "window" && p && p.id !== undefined && p.id !== -1)
        Store.sendWindow(p.id, root.label, "Sent " + (p.app || "the window") + " to " + disp);
      else if (DragController.kind === "lane" && p && p.name && String(p.desktop) !== root.label)
        Store.moveLane(p.name, root.label, null, "Moved the workspace to " + disp);
    }
  }
}
