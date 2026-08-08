// Bar widget: the active desktop's display name in a capsule, auto-placed just before
// the Workspace pills (niri-desktops.nix pins it to bar.widgets.center[0]). Click
// toggles the niri overview (where the switcher strip lives), scroll wheel cycles
// desktops, right-click renames IN PLACE: the pill turns into a text editor, exactly
// like the overview strip pills. The bar surface takes no keyboard input, so this
// field is a live mirror (text, caret, selection) of the hidden capture input in
// Main.qml, which holds an exclusive keyboard grab while editing; Enter or clicking
// anywhere else commits, Escape cancels. New desktops live on the Mod+Alt+N keybind.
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
  readonly property bool editing: main !== null && main.barEditing

  visible: main !== null && (main.desktops || []).length > 0
  implicitWidth: visible ? Math.max(nameLabel.implicitWidth, editing ? mirrorInput.contentWidth + Style.marginS : 0) + Style.marginM * 2 : 0
  implicitHeight: Style.getCapsuleHeightForScreen(screen?.name)
  radius: Style.radiusL
  color: hoverArea.containsMouse && !editing ? Color.mHover : Style.capsuleColor
  border.color: editing ? Color.mPrimary : Style.capsuleBorderColor
  border.width: editing ? 1 : Style.capsuleBorderWidth

  NText {
    id: nameLabel
    anchors.centerIn: parent
    visible: !root.editing
    text: root.main ? root.main.activeName : ""
    color: hoverArea.containsMouse ? Color.mOnHover : Color.mOnSurface
  }

  // The in-place editor: renders the capture input's state 1:1. readOnly because keys
  // never arrive here; cursorVisible forces the caret despite the lack of focus.
  TextInput {
    id: mirrorInput
    anchors.centerIn: parent
    width: root.width - Style.marginM
    visible: root.editing
    readOnly: true
    cursorVisible: root.editing
    horizontalAlignment: TextInput.AlignHCenter
    text: root.main ? root.main.barEditText : ""
    font.family: nameLabel.font.family
    font.pointSize: nameLabel.font.pointSize
    color: Color.mOnSurface
    selectionColor: Color.mPrimary
    selectedTextColor: Color.mOnPrimary

    Connections {
      target: root.main
      enabled: root.editing

      function onBarEditCursorChanged() {
        mirrorInput.cursorPosition = root.main.barEditCursor;
      }

      function onBarEditSelStartChanged() {
        mirrorInput.select(root.main.barEditSelStart, root.main.barEditSelEnd);
      }

      function onBarEditSelEndChanged() {
        mirrorInput.select(root.main.barEditSelStart, root.main.barEditSelEnd);
      }
    }
  }

  MouseArea {
    id: hoverArea
    anchors.fill: parent
    visible: !root.editing
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: ev => {
      if (!root.main)
        return;
      if (ev.button === Qt.RightButton)
        root.main.startBarRename();
      else
        Niri.dispatch(["toggle-overview"]);
    }
    onWheel: ev => {
      if (root.main)
        root.main.step(ev.angleDelta.y < 0 ? 1 : -1);
    }
  }
}
