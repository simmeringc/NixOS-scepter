// Bar widget: one capsule icon carrying the system's composition state (Main.qml
// computes it): a package dimmed when there is nothing to say, an up-arrow in accent
// when the running kernel is older than the built one and a reboot is owed, an
// alert-triangle in error red when a generation has been collected out of the store or
// /nix is nearly out of room. A crossed-out package means the overview has not answered
// yet: on a cold bar that lasts one probe, and if a read fails it is retried in thirty
// seconds rather than at the next ten-minute tick. It is drawn quiet rather than red,
// because "I do not know yet" is not a fault worth a colour.
//
// The icon also reports whether the APP is open: the NixOS Manager window is its own
// quickshell process with no taskbar presence, so at rest the capsule sits at the same
// dimmed weight security-manager uses for idle and comes up to full weight while the window
// exists. That brightening is the whole "which of these background QML apps is
// actually running" answer. A real alert never dims: severity outranks liveness, so an
// unbooted generation stays legible whether or not the app is open.
//
// Hover shows the numbers; click opens the app, or raises it when it is already up
// (`nixos-manager gui` does the raise itself, over niri IPC).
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

  readonly property string glyph: {
    if (severity === "attention")
      return "alert-triangle";
    if (severity === "reboot")
      return "arrow-big-up";
    if (severity === "unknown")
      return "package-off";
    return "package";
  }

  // Quiet states carry the liveness signal; loud ones keep their own colour.
  readonly property bool quiet: severity === "ok" || severity === "unknown"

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
    color: hoverArea.containsMouse ? Color.mOnHover : root.severity === "attention" ? Color.mError : root.severity === "reboot" ? Color.mPrimary : root.appRunning ? Color.mOnSurface : Color.mOnSurfaceVariant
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
      // Detached so the app outlives a shell restart, the same call security-manager's capsule
      // makes. `nixos-manager gui` is idempotent: a second press raises the existing
      // window rather than starting a second instance.
      Quickshell.execDetached(["nixos-manager", "gui"]);
      // The liveness probe is on a ten-second timer, which is the right cadence for
      // noticing a window that went away and much too slow for one the user just
      // opened. Look again once the process has had time to register.
      settleTimer.restart();
    }
  }

  Timer {
    id: settleTimer
    interval: 1200
    repeat: false
    onTriggered: {
      if (root.main)
        root.main.refreshLive();
    }
  }
}
