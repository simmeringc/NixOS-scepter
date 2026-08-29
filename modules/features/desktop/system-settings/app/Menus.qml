// The anchored-menu state, one menu at a time — the same ownership shape as the
// modal stack. A row's actions scale past two by collapsing into one of these:
// the caller builds items and anchors the menu to the control that opened it, and
// MenuLayer draws it clamped inside the window.
//
// Menus choose TARGETS; modals gate CONSEQUENCES. A destructive item selected
// here still goes through Modals.confirm — the menu never doubles as the gate.
pragma Singleton
import Quickshell

Singleton {
  id: root

  property bool open: false
  // [{label, run, danger?, enabled?, hint?}] — hint is quiet trailing text.
  property var items: []
  property string title: ""
  // Window coordinates of the anchor's bottom-left, from mapToItem(null, ...).
  property real x: 0
  property real y: 0

  function openAt(title_, items_, x_, y_) {
    title = title_ || "";
    items = items_ || [];
    x = x_;
    y = y_;
    open = items.length > 0;
  }

  function close() {
    open = false;
    items = [];
    title = "";
  }
}
