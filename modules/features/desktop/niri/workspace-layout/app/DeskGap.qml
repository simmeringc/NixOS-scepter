// The insertion gap between workspace rows: dropping a workspace's grip here reorders
// the strip, and the plugin renumbers so position stays the label. A drop into a
// slot the workspace already occupies is a no-op. The standard list arithmetic: a
// workspace coming from above the gap lands at gapIndex-1, from below at gapIndex.
import QtQuick
import qs

Item {
  id: root
  property int gapIndex: 1
  height: 8

  Rectangle {
    anchors.verticalCenter: parent.verticalCenter
    width: parent.width
    height: 2
    radius: 1
    color: Theme.accent
    visible: drop.containsDrag
  }

  DropArea {
    id: drop
    anchors.fill: parent
    keys: ["desktop"]
    enabled: !Store.busy

    onDropped: {
      const p = DragController.payload;
      if (!p || p.position === undefined || p.position < 1)
        return;
      const from = p.position;
      var to;
      if (from < root.gapIndex)
        to = root.gapIndex - 1;
      else
        to = root.gapIndex;
      if (to === from)
        return;
      Store.moveDesktop(from, to);
    }
  }
}
