// Bar widget: a live mini-map of the focused lane's scrolling layout. Each column is
// a bar whose width is that column's share of the screen, and the column holding the
// focused window is drawn in the accent colour.
//
// A glyph plus a number would have been less code and less use. The shape of the
// current workspace is the thing worth glancing at: how many columns, how wide, which
// one you are in. That is what this draws, and it is why the widget is a mini-map
// rather than a counter.
//
// Click opens the detail popup (owned by Main.qml): every lane, the saved presets, and
// the way through to the full observer window.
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
  readonly property var columns: main ? main.columns : []
  // An empty lane still gets a capsule, so the widget never disappears and take the
  // bar's spacing with it; it just shows the icon and no bars.
  readonly property bool hasMap: columns.length > 0

  visible: main !== null
  implicitWidth: visible ? content.implicitWidth + Style.marginM * 2 : 0
  implicitHeight: Style.getCapsuleHeightForScreen(screen?.name)
  radius: Style.radiusL
  color: hoverArea.containsMouse ? Color.mHover : Style.capsuleColor
  border.color: Style.capsuleBorderColor
  border.width: Style.capsuleBorderWidth

  Row {
    id: content
    anchors.centerIn: parent
    spacing: Style.marginXS

    NIcon {
      icon: "layout-columns"
      color: hoverArea.containsMouse ? Color.mOnHover : Color.mOnSurface
      pointSize: Style.fontSizeM
      anchors.verticalCenter: parent.verticalCenter
    }

    Row {
      id: map
      spacing: 2
      anchors.verticalCenter: parent.verticalCenter
      visible: root.hasMap

      Repeater {
        model: root.columns

        delegate: Rectangle {
          required property var modelData

          readonly property bool isFocused: root.main ? root.main.colFocused(modelData) : false

          // Real width, scaled and clamped. Without the clamp a maximized column
          // would push every other widget off the bar, and a sliver column would
          // render as nothing at all.
          width: {
            var w = root.main ? root.main.colWeight(modelData) : 100;
            return Math.max(3, Math.min(20, w / 95));
          }
          height: Math.round(root.implicitHeight * 0.42)
          radius: 2
          color: isFocused ? Color.mPrimary : (hoverArea.containsMouse ? Color.mOnHover : Color.mOnSurfaceVariant)
          opacity: isFocused ? 1 : 0.5
          anchors.verticalCenter: parent.verticalCenter

          Behavior on width {
            NumberAnimation {
              duration: 120
              easing.type: Easing.OutQuad
            }
          }
        }
      }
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
    onClicked: mouse => {
      TooltipService.hide();
      if (!root.main)
        return;
      // Middle click goes straight to the full observer, skipping the popup: the
      // popup is for a quick look, the window is for actually working in it.
      if (mouse.button === Qt.MiddleButton)
        root.main.openConsole();
      else
        root.main.detailOpen = !root.main.detailOpen;
    }
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
  }
}
