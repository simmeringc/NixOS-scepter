// Drag state, one gesture at a time. The mechanics are stock QtQuick drag-and-drop
// (each draggable moves an invisible proxy Item whose Drag attached property talks
// to DropAreas); this singleton carries what is being dragged so a DropArea can
// read the payload at drop time, and drives the ghost the overlay draws — the
// delegates themselves never move, because the model behind them refreshes live
// and a reflow mid-drag would pull the item out from under the pointer.
//
// While a drag is active the Store freezes model application (Store.setFrozen), so
// the DropAreas the pointer is over cannot be destroyed by a refresh landing
// mid-gesture. The freeze lifts on end(), applied queued state and all.
pragma Singleton
import QtQuick
import Quickshell
import qs

Singleton {
  id: root

  property bool active: false
  property string kind: "" // "desktop" | "lane" | "window"
  property var payload: null
  property string label: ""
  // The shell's ghost layer, set once at startup; draggables map their pointer
  // into it rather than threading an overlay reference through every component.
  property Item overlayItem: null
  // The store whose model application freezes while a gesture is in flight. Set by
  // the section owning the draggable surface (the workspaces sidebar assigns its
  // WorkspaceStore on load); null until such a section exists, and the freeze is
  // then simply skipped.
  property var freezeStore: null
  // Ghost position, in the overlay's coordinates; the draggable updates it.
  property real x: 0
  property real y: 0

  function start(kind_, payload_, label_) {
    kind = kind_;
    payload = payload_;
    label = label_;
    active = true;
    if (freezeStore)
      freezeStore.setFrozen(true);
  }

  function end() {
    active = false;
    kind = "";
    payload = null;
    label = "";
    if (freezeStore)
      freezeStore.setFrozen(false);
  }
}
