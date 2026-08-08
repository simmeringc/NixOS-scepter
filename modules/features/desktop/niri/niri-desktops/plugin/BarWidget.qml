// Bar widget: the active desktop's display name in a capsule, auto-placed just before
// the Workspace pills (niri-desktops.nix pins it to bar.widgets.center[0]). Click
// toggles the niri overview (where the switcher strip lives), scroll wheel cycles
// desktops, right-click opens the rename popup for the current desktop (new desktops
// live on the Mod+Alt+N keybind).
import QtQuick
import Quickshell
import Quickshell.Niri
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

  visible: main !== null && (main.desktops || []).length > 0
  implicitWidth: visible ? nameLabel.implicitWidth + Style.marginM * 2 : 0
  implicitHeight: Style.getCapsuleHeightForScreen(screen?.name)
  radius: Style.radiusL
  color: hoverArea.containsMouse ? Color.mHover : Style.capsuleColor
  border.color: Style.capsuleBorderColor
  border.width: Style.capsuleBorderWidth

  NText {
    id: nameLabel
    anchors.centerIn: parent
    text: root.main ? root.main.activeName : ""
    color: hoverArea.containsMouse ? Color.mOnHover : Color.mOnSurface
  }

  MouseArea {
    id: hoverArea
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: ev => {
      if (!root.main)
        return;
      if (ev.button === Qt.RightButton) {
        // Hand the editor overlay this pill's rect so the rename renders in place
        // (the bar window starts at the screen origin, so window coords work).
        const p = root.mapToGlobal(0, 0);
        root.main.openRenamePopupAt(p.x, p.y, root.width, root.height);
      } else {
        Niri.dispatch(["toggle-overview"]);
      }
    }
    onWheel: ev => {
      if (root.main)
        root.main.step(ev.angleDelta.y < 0 ? 1 : -1);
    }
  }
}
