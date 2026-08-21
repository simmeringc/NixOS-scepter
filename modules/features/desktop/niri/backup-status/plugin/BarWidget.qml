// Bar widget: a single cloud icon in a standard capsule, pinned to the start of the
// right cluster by backup-status.nix. Glyph + color carry the state (Main.qml
// computes both): cloud-check accent-less normal when healthy, cloud-x in error red
// on any failure, cloud-off dimmed while the backup layer is scaffolded-disabled,
// cloud-up in accent while a job runs, plain cloud for half-configured mixes. Hover
// shows the full three-signal detail via the shared tooltip; click opens Backrest.
// No other controls on purpose: the bar answers "am I safe", the dashboard does
// everything else (see Main.qml header for why there is no run-backup-now click).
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
  readonly property string severity: main ? main.severity : "off"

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
    icon: root.main ? root.main.glyph : "cloud-off"
    // One glyph formula bar-wide: the same 0.68-of-capsule the patched
    // BarPillHorizontal circles use, instead of NIcon's fixed 13pt default.
    pointSize: Style.toOdd(Style.getCapsuleHeightForScreen(root.screen?.name) * 0.68)
    color: hoverArea.containsMouse ? Color.mOnHover : root.severity === "failed" ? Color.mError : root.severity === "running" ? Color.mPrimary : root.severity === "off" ? Color.mOnSurfaceVariant : Color.mOnSurface
    opacity: root.severity === "off" ? 0.6 : 1
  }

  MouseArea {
    id: hoverArea
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onEntered: {
      if (root.main)
        TooltipService.show(root, root.main.detail, BarService.getTooltipDirection(root.screen?.name));
    }
    onExited: TooltipService.hide()
    onClicked: {
      TooltipService.hide();
      if (root.main)
        root.main.openDashboard();
    }
  }
}
