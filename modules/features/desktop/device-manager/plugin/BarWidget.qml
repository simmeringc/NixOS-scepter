// Bar widget: one capsule icon carrying the display situation (Main.qml polls the
// CLI's precomputed phase): a desktop glyph dimmed when everything is expected, a
// cast glyph in accent while a Moonlight session is live, an exclamation in warn
// amber when a display is unknown or a stream connector sits at its fallback, an X
// in error red when the streaming service failed or capture is erroring. Hover shows
// the situation; click opens the app, which is where every action lives.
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
  readonly property string phase: main ? main.phase : "idle"

  readonly property string glyph: {
    if (phase === "bad")
      return "device-desktop-x";
    if (phase === "attention")
      return "device-desktop-exclamation";
    if (phase === "streaming")
      return "cast";
    return "device-desktop";
  }

  // Amber for "wants a decision", straight from the app's health palette; the bar
  // has no warn color of its own.
  readonly property color warnColor: "#e0a63c"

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
    color: hoverArea.containsMouse ? Color.mOnHover : root.phase === "bad" ? Color.mError : root.phase === "attention" ? root.warnColor : root.phase === "streaming" ? Color.mPrimary : Color.mOnSurfaceVariant
    opacity: root.phase === "idle" ? 0.6 : 1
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
      // Straight to the app (its own quickshell instance, device-manager/app/).
      // Detached so it outlives a shell restart.
      Quickshell.execDetached(["device-manager", "gui"]);
    }
  }
}
