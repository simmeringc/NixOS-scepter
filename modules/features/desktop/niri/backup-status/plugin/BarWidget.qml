// Bar widget: one capsule with a status dot and a short age ("2h"), pinned to the
// start of the right cluster by backup-status.nix. Dot semantics: accent = healthy,
// error red = a job or the mount failed, dim = backup layer off (scaffolded-disabled,
// not an error). Hover shows the full three-signal detail via the shared tooltip;
// click opens Backrest. Deliberately no controls here: the bar answers "am I safe",
// the dashboard does everything else.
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
  readonly property bool off: main !== null && !main.configured && !main.mountOn

  visible: main !== null
  implicitWidth: visible ? row.implicitWidth + Style.marginM * 2 : 0
  implicitHeight: Style.getCapsuleHeightForScreen(screen?.name)
  radius: Style.radiusL
  color: hoverArea.containsMouse ? Color.mHover : Style.capsuleColor
  border.color: Style.capsuleBorderColor
  border.width: Style.capsuleBorderWidth

  Row {
    id: row
    anchors.centerIn: parent
    spacing: Style.marginS

    Rectangle {
      width: 8
      height: 8
      radius: 4
      anchors.verticalCenter: parent.verticalCenter
      color: root.main === null ? Color.mOnSurfaceVariant : root.main.anyFailed ? Color.mError : root.off ? Color.mOnSurfaceVariant : Color.mPrimary
      opacity: root.off ? 0.5 : 1
    }

    NText {
      id: label
      anchors.verticalCenter: parent.verticalCenter
      text: root.main ? root.main.summary : ""
      color: hoverArea.containsMouse ? Color.mOnHover : root.off ? Color.mOnSurfaceVariant : Color.mOnSurface
    }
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
