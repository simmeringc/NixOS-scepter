// Bar widget: the privacy dot. Hidden while nothing is listening; when the mic or camera
// goes live it appears as a red capsule with the relevant icon(s) and the program's name,
// macOS-style. Click toggles the detail popup (owned by Main.qml). State comes from
// Main.qml via pluginApi.mainInstance.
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
  radius: Style.radiusL
  // Reads as "recording": a tinted surface with an error-colour ring.
  color: hoverArea.containsMouse ? Color.mHover : Style.capsuleColor
  border.color: Color.mError
  border.width: 1

  Row {
    id: row
    anchors.centerIn: parent
    spacing: Style.marginXS

    NIcon {
      icon: "microphone"
      visible: root.main !== null && root.main.micActive
      color: Color.mError
      pointSize: Style.fontSizeM
      anchors.verticalCenter: parent.verticalCenter
    }
    NIcon {
      icon: "camera"
      visible: root.main !== null && root.main.camActive
      color: Color.mError
      pointSize: Style.fontSizeM
      anchors.verticalCenter: parent.verticalCenter
    }
    NText {
      text: root.main ? root.main.summary() : ""
      visible: text !== ""
      color: hoverArea.containsMouse ? Color.mOnHover : Color.mOnSurface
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
