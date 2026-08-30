// One window in the lane map. Sized by its neighbours, not by itself: the parent
// hands it a share of the row, so a tile's size on screen is its size on screen.
// Clicking focuses the real window; dragging the tile moves the window — onto
// another lane, a new-workspace zone, or another workspace. The whole tile is
// the handle (a grip would not fit the smallest tiles), with the click threshold
// separating the two gestures.
import QtQuick
import qs
import qs.workspaces

Rectangle {
  id: root

  property var win: ({})
  property bool parked: false

  readonly property string app: {
    var a = (win && win.app) ? String(win.app) : "?";
    // app_ids are reverse-DNS as often as not; the last segment is the name a person
    // would use for it.
    var dot = a.lastIndexOf(".");
    return dot >= 0 && dot < a.length - 1 ? a.slice(dot + 1) : a;
  }
  readonly property bool focused: win && win.focused === true

  radius: Theme.radius - 4
  color: hover.containsMouse || hover.drag.active ? Theme.cardHi : Theme.card
  border.color: focused ? Theme.accent : (win && win.urgent ? Theme.error : Theme.outline)
  border.width: focused || (win && win.urgent) ? 2 : 1
  opacity: parked ? 0.55 : 1
  clip: true

  Column {
    anchors.fill: parent
    anchors.margins: 6
    spacing: 1

    Text {
      width: parent.width
      text: root.app
      color: Theme.text
      font.pointSize: Theme.fontS
      font.bold: true
      elide: Text.ElideRight
    }

    Text {
      width: parent.width
      // Hidden rather than shrunk on a short tile: half a line of clipped text reads
      // as a rendering fault, an absent line reads as a small tile.
      visible: root.height > 42 && root.win && String(root.win.title || "") !== ""
      text: root.win ? String(root.win.title || "") : ""
      color: Theme.subtext
      font.pointSize: Theme.fontS
      elide: Text.ElideRight
      maximumLineCount: root.height > 74 ? 2 : 1
      wrapMode: Text.Wrap
    }
  }

  // Size readout, bottom-right, only where there is room for it.
  Text {
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    anchors.margins: 5
    visible: root.height > 58 && root.win && root.win.w
    text: root.win ? (root.win.w + "×" + root.win.h) : ""
    color: Theme.disabledText
    font.pointSize: Theme.fontS - 1
  }

  Rectangle {
    // Floating windows sit outside the scrolling grid, so the map marks them rather
    // than pretending they are part of a column.
    visible: root.win && root.win.floating === true
    anchors.top: parent.top
    anchors.right: parent.right
    anchors.margins: 5
    width: 6
    height: 6
    radius: 3
    color: Theme.accent
  }

  // The drag affordance, revealed on hover: the same grip glyph every draggable
  // in this app carries, so one visual means one thing. The whole tile is still
  // the handle (the smallest tiles have no room for a grip target); this only
  // says so.
  Column {
    visible: hover.containsMouse || hover.drag.active
    anchors.left: parent.left
    anchors.bottom: parent.bottom
    anchors.margins: 5
    spacing: 2
    opacity: 0.6

    Repeater {
      model: 2

      delegate: Row {
        spacing: 2

        Repeater {
          model: 2

          delegate: Rectangle {
            width: 2.5
            height: 2.5
            radius: 1.25
            color: Theme.subtext
          }
        }
      }
    }
  }

  Item {
    id: proxy
    width: 1
    height: 1
    Drag.active: hover.drag.active
    Drag.keys: ["window"]
    Drag.hotSpot.x: 0
    Drag.hotSpot.y: 0
  }

  MouseArea {
    id: hover
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.PointingHandCursor
    drag.target: proxy
    drag.threshold: 6
    // A Flickable ancestor (the page, or the sidebar when a tile is dragged over
    // it) would otherwise steal the grab mid-gesture.
    preventStealing: true

    onPressed: mouse => {
      proxy.x = mouse.x;
      proxy.y = mouse.y;
    }

    onClicked: {
      if (root.win && root.win.id !== undefined)
        WorkspaceStore.focusWindow(root.win.id);
    }

    drag.onActiveChanged: {
      if (drag.active) {
        DragController.start("window", {
                               "id": root.win ? root.win.id : -1,
                               "app": root.app
                             }, root.app);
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
