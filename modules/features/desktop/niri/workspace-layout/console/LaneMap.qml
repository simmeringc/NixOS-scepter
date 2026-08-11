// One workspace lane, drawn as the scrolling strip it actually is: columns left to
// right, stacked windows top to bottom inside a column, each sized by its real share
// of the lane. Proportional rather than uniform because the point of looking at a
// layout is seeing which window is hogging the width.
//
// niri's own numbers are used as the weights (window_size), so a maximized column
// looks maximized here. Windows niri reported no size for (rare, transient during a
// move) fall back to an equal share instead of collapsing to nothing.
import QtQuick
import qs

Rectangle {
  id: root

  property var lane: ({})
  // Row height for the strip. The header sits above it.
  property int stripHeight: 150

  readonly property var columns: (lane && lane.columns) ? lane.columns : []
  readonly property var floats: (lane && lane.floats) ? lane.floats : []
  readonly property bool parked: lane && lane.parked === true
  readonly property bool focused: lane && lane.focused === true

  readonly property int totalWeight: {
    var t = 0;
    for (var i = 0; i < columns.length; i++)
      t += colWeight(columns[i]);
    return t > 0 ? t : 1;
  }

  function colWeight(c) {
    // A column's width is its widest window; they are all the same width in niri, so
    // the first one answers it. 100 is the neutral share for an unknown size.
    if (!c || !c.windows || c.windows.length === 0)
      return 100;
    var w = c.windows[0].w;
    return (typeof w === "number" && w > 0) ? w : 100;
  }

  implicitHeight: header.implicitHeight + strip.height + Theme.padS * 3
  color: parked ? Theme.parked : "transparent"
  radius: Theme.radius
  border.color: focused ? Theme.accent : "transparent"
  border.width: focused ? 1 : 0

  Column {
    anchors.fill: parent
    anchors.margins: Theme.padS
    spacing: Theme.padS

    Row {
      id: header
      spacing: Theme.padS
      width: parent.width

      Text {
        text: root.lane && root.lane.name ? String(root.lane.name) : ("lane " + (root.lane ? root.lane.idx : "?"))
        color: root.focused ? Theme.accent : Theme.text
        font.pointSize: Theme.fontM
        font.bold: true
        anchors.verticalCenter: parent.verticalCenter

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            if (root.lane)
              Store.focusLane(root.lane.name ? root.lane.name : root.lane.idx);
          }
        }
      }

      Text {
        text: root.lane ? String(root.lane.output || "") : ""
        color: Theme.subtext
        font.pointSize: Theme.fontS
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
          text: "parked"
          color: Theme.subtext
          font.pointSize: Theme.fontS - 1
        }
      }

      Text {
        text: {
          var n = root.lane && root.lane.count !== undefined ? root.lane.count : 0;
          return n === 1 ? "1 window" : n + " windows";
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
        text: "empty"
        color: Theme.disabledText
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
            // Share of the lane width, minus this delegate's slice of the spacing.
            width: Math.max(56, (colRow.width - (root.columns.length - 1) * colRow.spacing)
                                * root.colWeight(modelData) / root.totalWeight)

            Column {
              anchors.fill: parent
              spacing: 3

              Text {
                text: "col " + (colItem.modelData ? colItem.modelData.index : "?")
                color: Theme.disabledText
                font.pointSize: Theme.fontS - 1
              }

              Repeater {
                model: colItem.wins

                delegate: WinTile {
                  required property var modelData
                  required property int index

                  win: modelData
                  parked: root.parked
                  width: colItem.width
                  height: Math.max(26, (colItem.height - 16 - (colItem.wins.length - 1) * 3)
                                       * ((typeof modelData.h === "number" && modelData.h > 0) ? modelData.h : 100)
                                       / colItem.rowWeight)
                }
              }
            }
          }
        }
      }
    }

    // Floating windows, listed after the strip: they have no column to belong to.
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
