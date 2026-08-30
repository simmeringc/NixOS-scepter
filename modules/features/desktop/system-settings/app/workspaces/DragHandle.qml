// The grip: a small dotted handle that starts a drag. One component so every
// draggable thing in the map advertises the same affordance and runs the same
// mechanics — an invisible proxy Item follows the pointer carrying the Drag
// attached state, DropAreas answer to its keys, and the visible delegate never
// moves (the model refreshes live; reflowing the dragged item mid-gesture would
// pull it out from under the pointer). DragController is the root shell's: one
// gesture at a time across every section, one ghost overlay.
import QtQuick
import qs

Item {
  id: root

  // What a drop of this handle means.
  property string kind: ""
  property var payload: null
  property string dragLabel: ""
  property bool enabled_: true

  implicitWidth: 14
  implicitHeight: 18
  opacity: enabled_ ? (ma.containsMouse || ma.drag.active ? 1.0 : 0.55) : 0.25

  // Six dots, two columns — the conventional grip glyph, drawn so it lands
  // identically at any scale.
  Column {
    anchors.centerIn: parent
    spacing: 3

    Repeater {
      model: 3

      delegate: Row {
        spacing: 3

        Repeater {
          model: 2

          delegate: Rectangle {
            width: 3
            height: 3
            radius: 1.5
            color: Theme.subtext
          }
        }
      }
    }
  }

  // The proxy the DropAreas see. Parented here but positioned in scene space by
  // the drag; its size stays 1x1 so it never occludes anything.
  Item {
    id: proxy
    width: 1
    height: 1
    Drag.active: ma.drag.active
    Drag.keys: [root.kind]
    Drag.hotSpot.x: 0
    Drag.hotSpot.y: 0
  }

  MouseArea {
    id: ma
    anchors.fill: parent
    hoverEnabled: true
    enabled: root.enabled_
    cursorShape: root.enabled_ ? (drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor) : Qt.ArrowCursor
    drag.target: proxy
    drag.threshold: 4
    // The monolith's sidebar scrolls, and a Flickable ancestor steals the pointer
    // grab ~10px into any vertical drag — right through a workspace reorder.
    preventStealing: true

    onPressed: mouse => {
      // Parent-space: the proxy is a child of this handle and the press position
      // is already in this handle's coordinates, so seeding it here puts the
      // proxy's scene position exactly under the cursor.
      proxy.x = mouse.x;
      proxy.y = mouse.y;
    }

    drag.onActiveChanged: {
      if (drag.active) {
        DragController.start(root.kind, root.payload, root.dragLabel);
      } else {
        proxy.Drag.drop();
        DragController.end();
      }
    }

    onPositionChanged: mouse => {
      if (drag.active && DragController.overlayItem !== null) {
        const p = root.mapToItem(DragController.overlayItem, mouse.x, mouse.y);
        DragController.x = p.x;
        DragController.y = p.y;
      }
    }
  }
}
