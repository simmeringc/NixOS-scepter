// Bar widget: the gear, in a standard capsule, placed immediately left of the keybind
// cheatsheet by noctalia-bar-order.nix. One constant glyph — the gear is the identity —
// with color carrying the worst-of state Main.qml polls: error red for bad, accent for
// warn, dimmed while nothing has been read (off). Hover spells out every section via the
// shared tooltip; click opens the System Settings window. No other controls on purpose:
// the bar answers "does anything want me", the window does everything else.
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
  readonly property string state_: main ? main.state_ : "off"

  visible: main !== null
  implicitWidth: visible ? icon.implicitWidth + Style.marginM * 2 : 0
  implicitHeight: Style.getCapsuleHeightForScreen(screen?.name)
  radius: Style.radiusL
  color: hoverArea.containsMouse ? Color.mHover : Style.capsuleColor
  border.color: Style.capsuleBorderColor
  border.width: Style.capsuleBorderWidth

  NIcon {
    id: icon
    anchors.centerIn: parent
    icon: "settings"
    // One glyph formula bar-wide: the same 0.68-of-capsule the patched
    // BarPillHorizontal circles use, instead of NIcon's fixed 13pt default.
    pointSize: Style.toOdd(Style.getCapsuleHeightForScreen(root.screen?.name) * 0.68)
    color: hoverArea.containsMouse ? Color.mOnHover : root.state_ === "bad" ? Color.mError : root.state_ === "warn" ? Color.mPrimary : root.state_ === "off" ? Color.mOnSurfaceVariant : Color.mOnSurface
    opacity: root.state_ === "off" ? 0.6 : 1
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
        root.main.openApp();
    }
  }
}
