// Bar widget: one capsule icon carrying the worst state across every drive and backup job
// (Main.qml reads it from the CLI): a drive glyph dimmed when nothing has been checked yet,
// the same glyph at full weight when everything checked is healthy, in accent when something
// wants a decision - a pending sector, a filesystem past 85 percent, a backup that has not
// run in two days, a filesystem never scrubbed - and an alert-triangle in error red when a
// drive is failing, a scrub found damage it cannot repair, or a backup job failed.
//
// THE DIM STATE IS "NOT CHECKED", NOT "FINE". That distinction is the whole reason this
// widget is worth having: green has to mean something was actually read. On a cold bar the
// dim glyph lasts until the collector's first run and then resolves; if it stays dim, the
// collector is not running, and that is exactly the thing you would otherwise never notice.
//
// Hover shows the per-drive and per-repository lines; click opens the app, which is where
// every action lives - including restoring a file, which is the one thing here that a bar
// popup could never do well.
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
  readonly property string phase: main ? main.phase : "off"

  readonly property string glyph: {
    if (phase === "bad")
      return "alert-triangle";
    return "hard-drive";
  }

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
    color: hoverArea.containsMouse ? Color.mOnHover : root.phase === "bad" ? Color.mError : root.phase === "warn" ? Color.mPrimary : root.phase === "off" ? Color.mOnSurfaceVariant : Color.mOnSurface
    opacity: root.phase === "off" ? 0.6 : 1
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
      // Straight to the app (its own quickshell instance, disk-manager/app/). Detached so
      // it outlives a shell restart. There is deliberately no intermediate panel: the app
      // carries every action and reads them better than a popup could, and a snapshot
      // browse in particular needs a real window.
      Quickshell.execDetached(["disk-manager", "gui"]);
    }
  }
}
