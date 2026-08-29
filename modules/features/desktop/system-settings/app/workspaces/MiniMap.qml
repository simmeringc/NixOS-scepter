// A saved layout, small: one line per workspace, one cell per lane, slivers for
// its columns. Enough to recognize a layout at a glance — "the three-terminal one"
// — without reading its name; not a diagram to study. Reads the compact `shape`
// field `wslayout list --json` carries (column counts per lane per workspace).
import QtQuick
import qs

Column {
  id: root

  // shape: workspaces with label and per-lane column counts, plus the loose lanes.
  property var shape: ({})

  readonly property var rows: {
    var out = [];
    const desks = (shape && shape.desktops) ? shape.desktops : [];
    for (var i = 0; i < desks.length && i < 4; i++)
      out.push({
                 "label": String(desks[i].label || "?"),
                 "lanes": desks[i].lanes || []
               });
    const loose = (shape && shape.loose) ? shape.loose : [];
    if (loose.length > 0 && out.length < 4)
      out.push({
                 "label": "·",
                 "lanes": loose
               });
    return out;
  }
  readonly property int hiddenRows: {
    const desks = (shape && shape.desktops) ? shape.desktops : [];
    return Math.max(0, desks.length - 4);
  }

  spacing: 3

  Repeater {
    model: root.rows

    delegate: Row {
      id: mmRow
      required property var modelData
      spacing: 4

      Text {
        text: mmRow.modelData.label
        color: Theme.disabledText
        font.pointSize: Theme.fontS - 2
        width: 10
        anchors.verticalCenter: parent.verticalCenter
      }

      Repeater {
        model: mmRow.modelData.lanes

        delegate: Rectangle {
          id: mmLane
          required property var modelData
          readonly property int cols: Math.max(0, Number(modelData))
          width: Math.max(14, 6 + cols * 9)
          height: 10
          radius: 2
          color: "transparent"
          border.color: Theme.outline
          border.width: 1
          anchors.verticalCenter: parent.verticalCenter

          Row {
            anchors.fill: parent
            anchors.margins: 2
            spacing: 1

            Repeater {
              model: mmLane.cols

              delegate: Rectangle {
                width: Math.max(2, (mmLane.width - 4 - (mmLane.cols - 1)) / Math.max(1, mmLane.cols))
                height: parent.height
                radius: 1
                color: Theme.subtext
                opacity: 0.7
              }
            }
          }
        }
      }
    }
  }

  Text {
    visible: root.hiddenRows > 0
    text: "+" + root.hiddenRows + (root.hiddenRows === 1 ? " more workspace" : " more workspaces")
    color: Theme.disabledText
    font.pointSize: Theme.fontS - 2
  }
}
