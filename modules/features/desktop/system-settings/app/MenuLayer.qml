// The one open menu, drawn above the content and clamped to the window: near the
// right edge it opens leftward, near the bottom it opens upward, so an anchor in
// a corner never spills a menu off-screen. The scrim eats the click that closes
// it; rows run and close in one act.
import QtQuick
import qs

Item {
  id: root
  anchors.fill: parent
  visible: Menus.open

  MouseArea {
    anchors.fill: parent
    onClicked: Menus.close()
    // A right-click on the scrim closes too rather than falling through.
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
  }

  Rectangle {
    id: card
    x: Math.max(4, Math.min(Menus.x, root.width - width - 4))
    y: Menus.y + height + 4 > root.height ? Math.max(4, Menus.y - height - 30) : Menus.y
    width: 230
    implicitHeight: rows.implicitHeight + 8
    radius: Theme.radius - 2
    color: Theme.card
    border.color: Theme.outline
    border.width: 1

    Column {
      id: rows
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: 4
      spacing: 1

      Text {
        visible: Menus.title !== ""
        text: Menus.title
        color: Theme.disabledText
        font.pointSize: Theme.fontS - 1
        leftPadding: 8
        topPadding: 4
        bottomPadding: 3
        width: parent.width
        elide: Text.ElideRight
      }

      Repeater {
        model: Menus.items

        delegate: Rectangle {
          id: row
          required property var modelData
          readonly property bool enabled_: modelData.enabled === undefined || modelData.enabled === true
          width: rows.width
          height: 28
          radius: Theme.radius - 6
          color: rowMouse.containsMouse && enabled_ ? (modelData.danger ? Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.18) : Theme.selection) : "transparent"

          Text {
            anchors.left: parent.left
            anchors.leftMargin: 8
            anchors.right: hintText.left
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            text: row.modelData.label || ""
            color: !row.enabled_ ? Theme.disabledText : (row.modelData.danger ? Theme.error : Theme.text)
            font.pointSize: Theme.fontS
            elide: Text.ElideRight
          }

          Text {
            id: hintText
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: row.modelData.hint || ""
            color: Theme.disabledText
            font.pointSize: Theme.fontS - 1
          }

          MouseArea {
            id: rowMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: row.enabled_ ? Qt.PointingHandCursor : Qt.ArrowCursor
            onClicked: {
              if (!row.enabled_)
                return;
              const fn = row.modelData.run;
              Menus.close();
              if (fn)
                fn();
            }
          }
        }
      }
    }
  }
}
