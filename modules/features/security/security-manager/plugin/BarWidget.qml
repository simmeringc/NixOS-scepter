// Bar widget: one capsule icon carrying the update pipeline's worst state (Main.qml
// computes it): shield-check dimmed when idle (the security-manager is empty), hourglass while
// a candidate ages, download in accent when the quarantine clock has run out and apply
// is waiting on the human press, alert-triangle in error red when the agent flagged an
// expedite, shield-x in error red when a candidate failed to build. Hover shows the
// per-candidate clocks; click opens the app, which is where every action lives.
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
    if (phase === "attention")
      return "shield-x";
    if (phase === "expedite")
      return "alert-triangle";
    if (phase === "ready")
      return "download";
    if (phase === "aging")
      return "hourglass";
    return "shield-check";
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
    color: hoverArea.containsMouse ? Color.mOnHover : root.phase === "attention" || root.phase === "expedite" ? Color.mError : root.phase === "ready" ? Color.mPrimary : root.phase === "idle" ? Color.mOnSurfaceVariant : Color.mOnSurface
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
      // Straight to the app (its own quickshell instance, security-manager/app/).
      // Detached so it outlives a shell restart. There is no intermediate panel: the
      // Security Manager already carries every action and reads them better than a popup did.
      Quickshell.execDetached(["security-manager", "gui"]);
    }
  }
}
