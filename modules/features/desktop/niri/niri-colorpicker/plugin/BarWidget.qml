// Bar widget: the color-picker glyph in a standard capsule, present ONLY while the
// resident Eyedropper instance is alive (Main.qml polls for it). Zero width when it is
// not, so the bar carries no trace of a picker that is not running. Hover shows RSS and
// uptime via the shared tooltip; left click opens the app window, middle click quits the
// resident instance (both actions live in Main.qml, beside the reasoning about what
// quitting costs).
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
  readonly property bool alive: main ? main.alive : false

  visible: alive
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
    icon: root.main ? root.main.glyph : "color-picker"
    // One glyph formula bar-wide: the same 0.68-of-capsule the patched
    // BarPillHorizontal circles use, instead of NIcon's fixed 13pt default.
    pointSize: Style.toOdd(Style.getCapsuleHeightForScreen(root.screen?.name) * 0.68)
    color: hoverArea.containsMouse ? Color.mOnHover : Color.mOnSurface
  }

  MouseArea {
    id: hoverArea
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
    cursorShape: Qt.PointingHandCursor
    onEntered: {
      if (root.main)
        TooltipService.show(root, root.main.detail, BarService.getTooltipDirection(root.screen?.name));
    }
    onExited: TooltipService.hide()
    onClicked: mouse => {
      TooltipService.hide();
      if (!root.main)
        return;
      if (mouse.button === Qt.MiddleButton)
        root.main.quitApp();
      else
        root.main.openApp();
    }
  }
}
