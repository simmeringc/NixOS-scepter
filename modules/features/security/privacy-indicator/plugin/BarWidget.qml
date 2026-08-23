// Bar widget: the privacy dot. Hidden while nothing is watching; when the mic, camera or
// screen goes live it appears as a red capsule with the relevant icon(s) only, no text:
// which program is capturing is deliberately kept out of the bar (by decision) and lives
// in the click-detail popup (owned by Main.qml). State comes from Main.qml via
// pluginApi.mainInstance.
import QtQuick
import Quickshell
import qs.Commons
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
  readonly property bool active: main !== null && main.anyActive


  visible: active
  implicitWidth: visible ? row.implicitWidth + Style.marginM * 2 : 0
  implicitHeight: Style.getCapsuleHeightForScreen(screen?.name)
  color: "transparent"

  // The capsule is an INNER rectangle at capsuleHeight, vertically centred: the
  // bar's loader stretches every widget root to the full bar height for click
  // area, so painting the root itself (this widget's old shape) rendered a
  // bar-height capsule flush with the screen edge, 6px taller than the stock
  // capsules, which all paint an inner rectangle exactly like this one.
  Rectangle {
    anchors.verticalCenter: parent.verticalCenter
    width: parent.width
    height: root.implicitHeight
    radius: Style.radiusL
    // Reads as "recording": a tinted surface with an error-color ring.
    color: hoverArea.containsMouse ? Color.mHover : Style.capsuleColor
    border.color: Color.mError
    border.width: 1
  }

  Row {
    id: row
    anchors.centerIn: parent
    spacing: Style.marginXS

    NIcon {
      icon: "microphone"
      visible: root.main !== null && root.main.micActive
      color: Color.mError
      pointSize: Style.toOdd(Style.getCapsuleHeightForScreen(root.screen?.name) * 0.68)
      anchors.verticalCenter: parent.verticalCenter
    }
    NIcon {
      icon: "camera"
      visible: root.main !== null && root.main.camActive
      color: Color.mError
      pointSize: Style.toOdd(Style.getCapsuleHeightForScreen(root.screen?.name) * 0.68)
      anchors.verticalCenter: parent.verticalCenter
    }
    NIcon {
      icon: "cast"
      visible: root.main !== null && root.main.screenActive
      color: Color.mError
      pointSize: Style.toOdd(Style.getCapsuleHeightForScreen(root.screen?.name) * 0.68)
      anchors.verticalCenter: parent.verticalCenter
    }
  }

  MouseArea {
    id: hoverArea
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: {
      if (root.main)
        root.main.detailOpen = !root.main.detailOpen;
    }
  }
}
