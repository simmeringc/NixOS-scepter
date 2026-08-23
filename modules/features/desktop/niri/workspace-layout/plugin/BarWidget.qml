// Bar widget: one capsule icon, a grid, that opens the Workspace Layout window. It
// carries almost no alarm, because the tool has almost none to carry: a parked lane is how
// a hidden workspace is stored, not a fault, so the counts live in the tooltip. The glyph
// changes for exactly one thing, niri not answering IPC at all (layout-off in error red),
// and even that waits for a second consecutive failed read. Main.qml explains the counter:
// before it, the icon flashed red on every shell start while the first probe was still in
// flight, which is the one way a status icon can be actively worse than no icon.
//
// What the icon DOES report is whether the app is open. The Workspace Layout window is
// its own quickshell process with no taskbar presence, so at rest the capsule sits at
// the dimmed weight security-manager uses for idle and comes up to full weight while the window
// exists. That is the "which of these background QML apps is actually running" answer,
// and it is the same treatment the nixos-manager capsule gets.
//
// Hover shows the session's shape; click opens the app, or raises it when it is already
// up (`wslayout gui` does the raise itself, over niri IPC).
import QtQuick
import Quickshell
import qs.Commons
import qs.Services.UI
import qs.Widgets

Rectangle {
  id: root

  property var pluginApi: null
  property ShellScreen screen
  property string widgetId: ""
  property string section: ""
  property int sectionWidgetIndex: -1
  property int sectionWidgetsCount: 0

  readonly property var main: pluginApi ? pluginApi.mainInstance : null
  readonly property string severity: main ? main.severity : "unknown"
  readonly property bool appRunning: main ? main.appRunning : false

  // "unknown" (no read yet, or one hiccup) keeps the grid: the icon's job is still to be
  // the door into the app, and it says nothing it cannot back up.
  readonly property string glyph: severity === "down" ? "layout-off" : "layout-grid"

  // Quiet states carry the liveness weight; the loud one keeps its own colour.
  readonly property bool quiet: severity !== "down"

  visible: main !== null
  implicitWidth: visible ? icon.implicitWidth + Style.marginM * 2 : 0
  implicitHeight: Style.getCapsuleHeightForScreen(screen?.name)
  radius: Style.radiusL
  color: hoverArea.containsMouse ? Color.mHover : Style.capsuleColor
  border.color: Style.capsuleBorderColor
  border.width: Style.capsuleBorderWidth

  // Reads as one pill with its in-group neighbours: GroupCapsule (symlinked beside
  // this file by noctalia-apps-group.nix) squares the joined corners and bridges
  // the widget gap.
  GroupCapsule {
    widgetId: root.widgetId
    section: root.section
    screenName: root.screen?.name ?? ""
  }

  NIcon {
    id: icon
    anchors.centerIn: parent
    icon: root.glyph
    // One glyph formula bar-wide: the same 0.68-of-capsule the patched
    // BarPillHorizontal circles use, instead of NIcon's fixed 13pt default.
    pointSize: Style.toOdd(Style.getCapsuleHeightForScreen(root.screen?.name) * 0.68)
    // A niri that has stopped answering is the one thing worth colouring; everything else
    // rides the liveness weight.
    color: hoverArea.containsMouse ? Color.mOnHover : root.severity === "down" ? Color.mError : root.appRunning ? Color.mOnSurface : Color.mOnSurfaceVariant
    opacity: root.quiet && !root.appRunning ? 0.6 : 1
  }

  MouseArea {
    id: hoverArea
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onEntered: {
      if (root.main)
        TooltipService.show(root, root.main.summary(), BarService.getTooltipDirection(root.screen?.name));
    }
    onExited: TooltipService.hide()
    onClicked: {
      TooltipService.hide();
      // Detached so the app outlives a shell restart, the same call the other two
      // capsules make. `wslayout gui` is idempotent: a second press raises the existing
      // window rather than starting a second instance.
      Quickshell.execDetached(["wslayout", "gui"]);
      // The probe is on a ten-second timer, which is right for noticing a window that
      // went away and much too slow for one just opened. Look again once the process
      // has had time to register.
      settleTimer.restart();
    }
  }

  Timer {
    id: settleTimer
    interval: 1200
    repeat: false
    onTriggered: {
      if (root.main)
        root.main.refresh();
    }
  }
}
