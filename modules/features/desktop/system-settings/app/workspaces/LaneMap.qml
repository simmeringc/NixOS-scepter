// One lane, drawn as the scrolling strip it actually is: columns left to right,
// stacked windows top to bottom inside a column, each sized by its real share of the
// strip. Proportional rather than uniform because the point of looking at a layout is
// seeing which window is taking the width.
//
// niri's own numbers are the weights (window_size), so a maximized column looks
// maximized here. A window niri reported no size for (transient, mid-move) falls back
// to an equal share instead of collapsing to nothing.
//
// Interactive: the grip drags the whole lane (reorder within its workspace, or
// drop on another workspace to move it); the strip is a drop target for window tiles;
// window tiles inside are themselves draggable. A lane that has no name yet
// (just created, the plugin names it within a pass) cannot be dragged or dropped
// on — there is no stable reference to move it by.
//
// Everything user-facing is a NAME, never an internal token: the model supplies
// `display` (a real lane name, or "Lane 2" for the plugin's desk:*·k
// plumbing) and `outputLabel` (the monitor, not the connector). See wslayout.sh.
import QtQuick
import qs
import qs.workspaces

Rectangle {
  id: root

  property var lane: ({})
  // Which workspace this strip renders under ("" for the loose section — loose lanes
  // drag nowhere because there is no workspace bookkeeping to move).
  property string desktopLabel: ""
  // Which display's set the owning workspace belongs to ("" = primary).
  property string setKey: ""
  // Height of the strip itself; the header sits above it. Set by the page from the
  // space actually available.
  property int stripHeight: 150
  // Set on the first lane of the page so the explainers appear once instead
  // of on every strip: the column explainer inside, and the lane/display
  // info dots on the header. Repetition was noise pretending to be help.
  property bool showColumnHelp: false
  property bool showLaneHelp: false

  readonly property var columns: (lane && lane.columns) ? lane.columns : []
  readonly property var floats: (lane && lane.floats) ? lane.floats : []
  readonly property bool parked: lane && lane.parked === true
  readonly property bool focused: lane && lane.focused === true
  readonly property string laneName: lane && lane.name ? String(lane.name) : ""

  readonly property int totalWeight: {
    var t = 0;
    for (var i = 0; i < columns.length; i++)
      t += colWeight(columns[i]);
    return t > 0 ? t : 1;
  }

  function colWeight(c) {
    // Every window in a niri column shares the column's width, so the first one
    // answers for it. 100 is the neutral share for an unknown size.
    if (!c || !c.windows || c.windows.length === 0)
      return 100;
    var w = c.windows[0].w;
    return (typeof w === "number" && w > 0) ? w : 100;
  }

  implicitHeight: header.implicitHeight + strip.height + Theme.padS * 3
  color: parked ? Theme.parked : "transparent"
  radius: Theme.radius
  border.color: winDrop.containsDrag ? Theme.accent : (focused ? Theme.accent : "transparent")
  border.width: winDrop.containsDrag ? 2 : (focused ? 1 : 0)

  // Window tiles land anywhere on the strip. Accepting only named lanes keeps the
  // move a stable name reference; the Store explains the settling case.
  DropArea {
    id: winDrop
    anchors.fill: parent
    keys: ["window"]
    enabled: root.laneName !== "" && !WorkspaceStore.busy

    onDropped: {
      const p = DragController.payload;
      if (p && p.id !== undefined && p.id !== -1)
        WorkspaceStore.moveWindowToLane(p.id, root.laneName);
    }
  }

  HoverHandler {
    id: laneHover
  }

  // The lane's action cluster, revealed on hover — the suite's per-row rule,
  // and its scaling rule: two inline controls is the ceiling, so the move (a
  // choice among N workspaces) is a menu and only close stays a bare button. The
  // menu is the discoverable sibling of the grip drag: same verbs, no gesture to
  // know.
  Row {
    visible: laneHover.hovered && root.laneName !== "" && !DragController.active
    anchors.top: parent.top
    anchors.right: parent.right
    anchors.margins: Theme.padS
    spacing: 4

    Rectangle {
      id: moveBtn
      width: moveText.implicitWidth + 14
      height: 20
      radius: Theme.radius - 6
      color: moveMouse.containsMouse ? Theme.selection : Qt.rgba(Theme.card.r, Theme.card.g, Theme.card.b, 0.9)
      border.color: moveMouse.containsMouse ? Theme.accent : Theme.outline
      border.width: 1

      Text {
        id: moveText
        anchors.centerIn: parent
        text: "Move to ▾"
        color: moveMouse.containsMouse ? Theme.text : Theme.subtext
        font.pointSize: Theme.fontS - 1
      }

      MouseArea {
        id: moveMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
          var items = [];
          const disp = root.lane ? String(root.lane.display || "") : "";
          // Every online set's workspaces are targets; the device qualifies the
          // entry only once a second display exists (the D5 rule).
          const sets = WorkspaceStore.sets.length > 0 ? WorkspaceStore.sets : [{
              "key": "",
              "device": "",
              "desktops": WorkspaceStore.desktops
            }];
          const multi = sets.length > 1;
          for (var s = 0; s < sets.length; s++) {
            const sk = String(sets[s].key || "");
            const sdev = String(sets[s].device || sets[s].output || "");
            const dl = sets[s].desktops || [];
            for (var i = 0; i < dl.length; i++) {
              const d = dl[i];
              if (String(d.label) === root.desktopLabel && sk === root.setKey)
                continue;
              (function (dd, ddKey, ddDev) {
                // Ten lanes per workspace; a full one is listed but says so and
                // does not pretend to accept an eleventh.
                const full = (dd.lanes || []).length >= 10;
                const target = String(dd.display || dd.label) + (multi && ddKey !== "" ? " on " + ddDev : "");
                items.push({
                             "label": target,
                             "hint": full ? "full" : (dd.active ? "on screen" : ""),
                             "enabled": !full,
                             "run": function () {
                               WorkspaceStore.moveLane(root.laneName, dd.label, null, "Moved " + disp + " to " + target, ddKey);
                             }
                           });
              })(d, sk, sdev);
            }
          }
          const ownSet = WorkspaceStore.setOf(root.setKey);
          items.push({
                       "label": "+ New workspace",
                       "enabled": (ownSet !== null ? (ownSet.desktops || []).length : WorkspaceStore.desktops.length) < 10,
                       "run": function () {
                         WorkspaceStore.createDesktop("lane", root.laneName, "New workspace created from " + disp, root.setKey);
                       }
                     });
          const p = moveBtn.mapToItem(null, 0, moveBtn.height + 4);
          Menus.openAt("Move " + disp + " to", items, p.x, p.y);
        }
      }
    }

    // Close: occupied asks its windows (apps may prompt) and the emptied
    // lane removes itself; a user-named one keeps its name until closed
    // again; an empty one is removed outright.
    Rectangle {
      width: 20
      height: 20
      radius: Theme.radius - 6
      color: closeMouse.containsMouse ? Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.22) : Qt.rgba(Theme.card.r, Theme.card.g, Theme.card.b, 0.9)
      border.color: closeMouse.containsMouse ? Theme.error : Theme.outline
      border.width: 1

      Text {
        anchors.centerIn: parent
        text: "✕"
        color: closeMouse.containsMouse ? Theme.error : Theme.subtext
        font.pointSize: Theme.fontS
      }

      MouseArea {
        id: closeMouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
          const disp = root.lane ? String(root.lane.display || "") : "";
          const n = root.lane && root.lane.count !== undefined ? root.lane.count : 0;
          Modals.confirm({
                          title: "Close " + disp + "?",
                          body: n > 0 ? "Asks its " + n + (n === 1 ? " window" : " windows") + " to close — apps with unsaved work get to prompt. The emptied lane removes itself; one you named yourself keeps its name until you close it again." : "The lane is empty; it is removed now.",
                          actionLabel: "Close lane",
                          danger: n > 0,
                          run: function () {
                            WorkspaceStore.closeWorkspaceByName(root.laneName, n > 0 ? "Asked " + n + (n === 1 ? " window" : " windows") + " on " + disp + " to close" : "Removed " + disp);
                          }
                        });
        }
      }
    }
  }

  Column {
    anchors.fill: parent
    anchors.margins: Theme.padS
    spacing: Theme.padS

    Row {
      id: header
      spacing: Theme.padS
      width: parent.width

      DragHandle {
        kind: "lane"
        // Loose lanes (desktopLabel "") drag too: dropping one on a workspace is
        // adoption, exactly moveLane's null-membership case.
        enabled_: root.laneName !== "" && !WorkspaceStore.busy
        payload: ({
                    "name": root.laneName,
                    "desktop": root.desktopLabel,
                    "set": root.setKey
                  })
        dragLabel: root.lane ? String(root.lane.display || "") : ""
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        id: nameText
        text: root.lane ? String(root.lane.display || "") : ""
        color: root.focused ? Theme.accent : Theme.text
        font.pointSize: Theme.fontM
        font.bold: true
        anchors.verticalCenter: parent.verticalCenter

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          hoverEnabled: true
          onClicked: {
            if (root.lane)
              WorkspaceStore.focusLane(root.lane.name ? root.lane.name : root.lane.idx);
          }
        }
      }

      InfoDot {
        visible: root.showLaneHelp
        topic: "lane"
        anchors.verticalCenter: parent.verticalCenter
      }

      Text {
        text: "on " + (root.lane ? String(root.lane.outputLabel || "") : "")
        color: Theme.subtext
        font.pointSize: Theme.fontS
        anchors.verticalCenter: parent.verticalCenter
      }

      InfoDot {
        visible: root.showLaneHelp
        topic: "display"
        size: 13
        anchors.verticalCenter: parent.verticalCenter
      }

      Rectangle {
        visible: root.parked
        anchors.verticalCenter: parent.verticalCenter
        implicitWidth: parkedLabel.implicitWidth + 10
        implicitHeight: parkedLabel.implicitHeight + 4
        radius: 4
        color: Theme.selection
        Text {
          id: parkedLabel
          anchors.centerIn: parent
          text: "off-screen"
          color: Theme.subtext
          font.pointSize: Theme.fontS - 1
        }
      }

      Text {
        text: {
          var n = root.lane && root.lane.count !== undefined ? root.lane.count : 0;
          return "·  " + n + (n === 1 ? " window" : " windows");
        }
        color: Theme.disabledText
        font.pointSize: Theme.fontS
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    // The strip itself.
    Item {
      id: strip
      width: parent.width
      height: root.stripHeight

      Text {
        anchors.centerIn: parent
        visible: root.columns.length === 0 && root.floats.length === 0
        text: winDrop.containsDrag ? "drop here" : "empty"
        color: winDrop.containsDrag ? Theme.accent : Theme.disabledText
        font.pointSize: Theme.fontS
      }

      Row {
        id: colRow
        anchors.fill: parent
        spacing: 4

        Repeater {
          model: root.columns

          delegate: Item {
            id: colItem
            required property var modelData
            required property int index

            readonly property var wins: modelData && modelData.windows ? modelData.windows : []
            readonly property int rowWeight: {
              var t = 0;
              for (var i = 0; i < wins.length; i++) {
                var h = wins[i].h;
                t += (typeof h === "number" && h > 0) ? h : 100;
              }
              return t > 0 ? t : 1;
            }

            height: colRow.height
            // Share of the strip width, minus this delegate's slice of the spacing.
            width: Math.max(56, (colRow.width - (root.columns.length - 1) * colRow.spacing)
                                * root.colWeight(modelData) / root.totalWeight)

            Column {
              anchors.fill: parent
              spacing: 3

              Row {
                spacing: 4
                height: 14

                Text {
                  text: {
                    var n = colItem.wins.length;
                    return "Column " + (colItem.modelData ? colItem.modelData.index : "?")
                      + (n > 1 ? "  ·  " + n + " stacked" : "");
                  }
                  color: Theme.disabledText
                  font.pointSize: Theme.fontS - 1
                  anchors.verticalCenter: parent.verticalCenter
                }

                InfoDot {
                  // Once per page, on the first column of the first lane: the
                  // explanation is about columns in general, and repeating the dot on
                  // every column would be noise pretending to be help.
                  visible: root.showColumnHelp && colItem.index === 0
                  topic: "column"
                  size: 12
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              Repeater {
                model: colItem.wins

                delegate: WinTile {
                  required property var modelData
                  required property int index

                  win: modelData
                  parked: root.parked
                  width: colItem.width
                  height: Math.max(26, (colItem.height - 17 - (colItem.wins.length - 1) * 3)
                                       * ((typeof modelData.h === "number" && modelData.h > 0) ? modelData.h : 100)
                                       / colItem.rowWeight)
                }
              }
            }
          }
        }
      }
    }

    // Floating windows, listed after the strip: they sit outside the scrolling grid,
    // so they have no column to belong to.
    Flow {
      width: parent.width
      spacing: 4
      visible: root.floats.length > 0

      Repeater {
        model: root.floats

        delegate: WinTile {
          required property var modelData
          win: modelData
          parked: root.parked
          width: 190
          height: 46
        }
      }
    }
  }
}
