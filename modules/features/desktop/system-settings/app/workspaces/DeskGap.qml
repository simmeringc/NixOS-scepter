// The insertion gap between workspace rows: dropping a workspace's grip here reorders
// the strip, and the plugin renumbers so position stays the label. A drop into a
// slot the workspace already occupies is a no-op. The standard list arithmetic: a
// workspace coming from above the gap lands at gapIndex-1, from below at gapIndex.
import QtQuick
import qs
import qs.workspaces

Item {
  id: root
  property int gapIndex: 1
  // Which display's strip this gap reorders ("" = primary); a grip carried from
  // another set's section is refused — cross-display workspace moves are the
  // recovery/merge verbs' business, not a sidebar reorder.
  property string setKey: ""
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
    enabled: !WorkspaceStore.busy

    onDropped: {
      const p = DragController.payload;
      if (!p || p.position === undefined || p.position < 1)
        return;
      if (String(p.set || "") !== root.setKey) {
        WorkspaceStore.lastError = "reorder workspaces — a workspace stays on its own display; use the recovery area or lane moves to cross displays";
        return;
      }
      const from = p.position;
      var to;
      if (from < root.gapIndex)
        to = root.gapIndex - 1;
      else
        to = root.gapIndex;
      if (to === from)
        return;
      WorkspaceStore.moveDesktop(from, to, root.setKey);
    }
  }
}
