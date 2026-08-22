// One desktop in the map: header (grip, clickable name, state chip), its workspaces
// with drop gaps between them, and — on the active desktop — the new-workspace
// zone. The desktop-to-desktop insertion gaps live in shell.qml between rows; this
// file owns everything inside one desktop.
//
// Drops are routed, never interpreted twice: a workspace dropped in a gap becomes a
// reorder when it already lives here and a move-with-position when it does not; a
// window dropped on the body takes the plugin's destination ladder (sendWindow),
// on a strip the exact workspace (LaneMap), on the new-workspace zone a fresh lane.
import QtQuick
import qs

Column {
  id: root

  property var desk: ({})
  property int stripHeight: 150
  property bool firstRow: false
  property Item overlay: null

  readonly property string label: desk && desk.label ? String(desk.label) : ""
  readonly property bool isActive: desk && desk.active === true
  readonly property var lanes: desk && desk.lanes ? desk.lanes : []
  readonly property int position: desk && desk.position ? desk.position : -1

  spacing: 2
  width: parent ? parent.width : 0

  Row {
    spacing: Theme.padS
    height: deskName.implicitHeight + 6

    DragHandle {
      kind: "desktop"
      enabled_: root.position > 0 && !Store.busy
      payload: ({
                  "position": root.position,
                  "label": root.label
                })
      dragLabel: root.desk ? String(root.desk.display || "") : ""
      overlay: root.overlay
      anchors.verticalCenter: parent.verticalCenter
    }

    Text {
      id: deskName
      // The desktop's own name, "index - name" with "Desktop" standing in until
      // renamed — byte for byte what the bar pill shows.
      text: root.desk ? String(root.desk.display || "") : ""
      color: root.isActive ? Theme.accent : Theme.text
      font.pointSize: Theme.fontL
      font.bold: true
      anchors.verticalCenter: parent.verticalCenter

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        // Click switches (the map is the escape hatch, and going there is the
        // most common reason to click a desktop); double-click renames. The
        // switch waits out the double-click window so a rename does not first
        // yank the session to the desktop being renamed.
        Timer {
          id: singleClick
          interval: 260
          repeat: false
          onTriggered: {
            if (!root.isActive && root.position > 0)
              Store.switchToDesktop(root.position);
          }
        }

        onClicked: singleClick.restart()
        onDoubleClicked: {
          singleClick.stop();
          Modals.prompt({
                          title: "Rename desktop",
                          body: "The name only. Its index stays in front of it, here and on the bar.",
                          // Seeds the bare name, never `display`: display already
                          // carries the "1 - " prefix, and committing that back
                          // would render "1 - 1 - foo".
                          value: root.desk ? String(root.desk.name || "") : "",
                          placeholder: "Desktop",
                          run: function (name) {
                            Store.renameDesktop(root.position, name);
                          }
                        });
        }
      }
    }

    InfoDot {
      topic: "desktop"
      anchors.verticalCenter: parent.verticalCenter
    }

    Rectangle {
      visible: root.isActive
      anchors.verticalCenter: parent.verticalCenter
      implicitWidth: activeLabel.implicitWidth + 10
      implicitHeight: activeLabel.implicitHeight + 4
      radius: 4
      color: Theme.selection
      Text {
        id: activeLabel
        anchors.centerIn: parent
        text: "on screen"
        color: Theme.accent
        font.pointSize: Theme.fontS - 1
      }
    }

    Text {
      visible: !root.isActive
      text: "click to switch"
      color: Theme.disabledText
      font.pointSize: Theme.fontS
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  // Workspaces, each preceded by a drop gap; the final gap follows the list. The
  // gap index is the 1-based position a dropped workspace takes.
  Repeater {
    model: root.lanes

    delegate: Column {
      id: laneWrap
      required property var modelData
      required property int index
      width: root.width
      spacing: 2

      LaneGap {
        gapIndex: laneWrap.index + 1
        deskLabel: root.label
        laneList: root.lanes
        width: root.width
      }

      LaneMap {
        lane: laneWrap.modelData
        desktopLabel: root.label
        width: root.width
        showColumnHelp: root.firstRow && laneWrap.index === 0
        stripHeight: root.stripHeight
        overlay: root.overlay
      }
    }
  }

  LaneGap {
    gapIndex: root.lanes.length + 1
    deskLabel: root.label
    laneList: root.lanes
    width: root.width
  }

  // The new-workspace zone, active desktop only: dropping a window here gives it a
  // fresh lane at the end of the strip (the plugin names the spare and moves the
  // window in one batch). Hidden desktops take window drops on their body instead.
  Rectangle {
    visible: root.isActive
    width: root.width
    height: 34
    radius: Theme.radius
    color: newLaneDrop.containsDrag ? Theme.selection : "transparent"
    border.color: newLaneDrop.containsDrag ? Theme.accent : Theme.outline
    border.width: 1

    Text {
      anchors.centerIn: parent
      text: "drop a window here for a new workspace"
      color: newLaneDrop.containsDrag ? Theme.accent : Theme.disabledText
      font.pointSize: Theme.fontS
    }

    DropArea {
      id: newLaneDrop
      anchors.fill: parent
      keys: ["window"]
      enabled: !Store.busy

      onDropped: {
        const p = DragController.payload;
        if (p && p.id !== undefined && p.id !== -1)
          Store.newLaneFor(p.id);
      }
    }
  }

  // The whole-desktop drop body for hidden desktops: a window lands via the
  // plugin's ladder (last-focused lane, first lane, anchor), a workspace appends.
  // Rendered as a slim strip under the lanes rather than a full-row overlay, so it
  // never fights the per-lane targets above it.
  Rectangle {
    visible: !root.isActive
    width: root.width
    height: 30
    radius: Theme.radius
    color: bodyDrop.containsDrag ? Theme.selection : "transparent"
    border.color: bodyDrop.containsDrag ? Theme.accent : "transparent"
    border.width: 1

    Text {
      anchors.centerIn: parent
      visible: bodyDrop.containsDrag
      text: DragController.kind === "window" ? "send window to this desktop" : "move workspace to this desktop"
      color: Theme.accent
      font.pointSize: Theme.fontS
    }

    DropArea {
      id: bodyDrop
      anchors.fill: parent
      keys: ["window", "lane"]
      enabled: !Store.busy

      onDropped: {
        const p = DragController.payload;
        if (DragController.kind === "window" && p && p.id !== undefined && p.id !== -1)
          Store.sendWindow(p.id, root.label);
        else if (DragController.kind === "lane" && p && p.name && String(p.desktop) !== root.label)
          Store.moveLane(p.name, root.label, null);
      }
    }
  }

  // The insertion gap between workspaces: reorder within this desktop, or arrival
  // position when the workspace comes from another one. An inline component is its
  // own scope — everything it needs arrives as a property, never through an outer
  // id (which an inline component cannot see).
  component LaneGap: Item {
    id: gap
    property int gapIndex: 1
    property string deskLabel: ""
    property var laneList: []
    height: 8

    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width
      height: 2
      radius: 1
      color: Theme.accent
      visible: gapDrop.containsDrag
    }

    DropArea {
      id: gapDrop
      anchors.fill: parent
      keys: ["lane"]
      enabled: !Store.busy

      onDropped: {
        const p = DragController.payload;
        if (!p || !p.name)
          return;
        if (String(p.desktop) === gap.deskLabel) {
          // Reorder: current display order with the dragged workspace re-seated
          // at the gap. Indices are recomputed after removal, the standard
          // list-reorder arithmetic; a drop into its own slot is a no-op.
          var names = [];
          for (var i = 0; i < gap.laneList.length; i++)
            names.push(String(gap.laneList[i].name));
          const fromIx = names.indexOf(String(p.name));
          if (fromIx === -1)
            return;
          names.splice(fromIx, 1);
          var at = gap.gapIndex - 1;
          if (fromIx < gap.gapIndex - 1)
            at = gap.gapIndex - 2;
          if (at < 0)
            at = 0;
          if (at > names.length)
            at = names.length;
          if (names[at] === String(p.name))
            return;
          names.splice(at, 0, String(p.name));
          Store.reorderLanes(gap.deskLabel, names);
        } else {
          Store.moveLane(p.name, gap.deskLabel, gap.gapIndex);
        }
      }
    }
  }
}
