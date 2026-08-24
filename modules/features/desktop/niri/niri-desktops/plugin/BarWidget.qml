// Bar widget: the active workspace's display name in a capsule, auto-placed just before
// the Lane pills (niri-desktops.nix pins it to bar.widgets.center[0]). Click
// toggles the niri overview (where the switcher strip lives), scroll wheel cycles
// workspaces, middle-click closes the workspace it names (the same cascade the overview
// strip pill's X runs), right-click renames IN PLACE: the pill turns into a text editor, exactly
// like the overview strip pills. The bar surface takes no keyboard input, so this
// field is a live mirror (text, caret, selection) of the hidden capture input in
// Main.qml, which holds an exclusive keyboard grab while editing; Enter or clicking
// anywhere else commits, Escape cancels. New workspaces live on the Mod+Alt+N keybind.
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
  // The set living on THIS screen: each display's bar shows its own workspaces (the
  // stock lane pills beside this capsule are per-output natively, so the pair
  // agrees). Screens that are no set's display fall back to the primary row.
  readonly property var mySet: main !== null ? main.setForScreen(screen ? screen.name : "") : null
  readonly property string myKey: mySet !== null ? mySet.key : ""
  readonly property bool editing: main !== null && main.editOpen && main.editSource === "bar" && main.editSetKey === myKey

  visible: main !== null && mySet !== null && (mySet.pills || []).length > 0
  // Hugs what you type, the same as the lane pills. Two traps here: a hardcoded
  // width floor snaps the capsule to a fixed width the moment an edit starts, and
  // flooring on nameLabel.implicitWidth measures the OLD name while editing, so the
  // capsule cannot shrink as you delete. The floor is the capsule's own height - enough to be a
  // visible field when the name is empty, and proportional instead of a magic number.
  // Style.margin2M, spelled the same as every other pill in this plugin and in the
  // patched lane pill, so the shared padding is greppable rather than three equal numbers
  // that happen to agree.
  implicitWidth: visible ? (editing ? Math.max(editRow.implicitWidth + Style.marginS, implicitHeight) : nameLabel.implicitWidth) + Style.margin2M : 0
  implicitHeight: Style.getCapsuleHeightForScreen(screen?.name)
  color: "transparent"

  // The capsule is an INNER rectangle, vertically centred: the bar's loader
  // stretches every widget root to the full bar height for click area, so painting
  // the root itself (this widget's old shape) rendered a bar-height capsule flush
  // with the screen edge. Full capsuleHeight, the same as every capsule on the bar:
  // the 0.9 lane-pill ratio went with bar-density's pillSize move to 1.0 —
  // one capsule height across the whole bar, by request (2026-08-19).
  Rectangle {
    id: capsule
    anchors.verticalCenter: parent.verticalCenter
    width: parent.width
    height: root.implicitHeight
    radius: Style.radiusL
    // While editing the capsule reads as a text field: recessed surface + accent ring.
    color: root.editing ? Color.mSurface : (hoverArea.containsMouse ? Color.mHover : Style.capsuleColor)
    border.color: root.editing ? Color.mPrimary : Style.capsuleBorderColor
    border.width: root.editing ? 1 : Style.capsuleBorderWidth

    // The closing wash: this capsule's copy of the overview strip pill's, driven by the
    // plugin's closeFlashDesk so the same close flashes on whichever surface shows it
    // (Main.qml carries the note on why the acknowledgment exists and why it overlays
    // rather than joins the tone map). Inside the capsule, so it takes the capsule's
    // shape and paints under the name, which is a sibling of the capsule and drawn
    // after it. The empty-label guard is the parking output's settle: qualLabel("") is
    // "", which would match a cleared closeFlashDesk and wash the capsule for nothing.
    Rectangle {
      anchors.fill: parent
      radius: capsule.radius
      color: Color.mError
      opacity: root.main !== null && root.mySet !== null && root.mySet.activeLabel !== "" && root.main.closeFlashDesk === root.main.qualLabel(root.mySet.activeLabel, root.myKey) ? 0.7 : 0
      visible: opacity > 0

      Behavior on opacity {
        NumberAnimation {
          duration: Style.animationFast
          easing.type: Easing.OutQuad
        }
      }
    }
  }

  // "index - name", composed in Main.qml so this capsule and the overview switcher strip
  // spell a workspace the same way. The index leads because it is what you press to get
  // here.
  NText {
    id: nameLabel
    anchors.centerIn: parent
    visible: !root.editing
    text: root.mySet ? root.mySet.activePillText : ""
    color: hoverArea.containsMouse ? Color.mOnHover : Color.mOnSurface
  }

  // The in-place editor: renders the capture input's state 1:1. readOnly because keys
  // never arrive here; cursorVisible forces the caret despite the lack of focus.
  // Selection highlight is the config's canonical blue, Catppuccin Mocha #89b4fa (the
  // GTK theme accent, also shipped as the Catppuccin-Blue Noctalia scheme accent in
  // noctalia-colorschemes.nix), with dark Catppuccin crust text on top: lighter and
  // friendlier than Qt's default dark steel blue.
  //
  // The index sits OUTSIDE the editable part, matching the strip and lane pills: it is
  // not yours to type over, and keeping it painted means the capsule reads the same
  // mid-rename as it will after.
  Row {
    id: editRow
    anchors.centerIn: parent
    visible: root.editing
    spacing: 0

    NText {
      anchors.verticalCenter: parent.verticalCenter
      text: (root.mySet ? root.mySet.activeLabel : "") + " - "
      color: Color.mOnSurface
    }

    TextInput {
      id: mirrorInput
      anchors.verticalCenter: parent.verticalCenter
      readOnly: true
      cursorVisible: root.editing
      // The mirror never has focus, and TextInput only RENDERS its selection while
      // focused unless persistentSelection is on. This is what actually paints the
      // highlight.
      persistentSelection: true
      // Room for the caret on an empty name.
      width: Math.max(contentWidth, 2)
      text: root.main ? root.main.barEditText : ""
      font.family: nameLabel.font.family
      font.pointSize: nameLabel.font.pointSize
      color: Color.mOnSurface
      selectionColor: "#89b4fa"
      selectedTextColor: "#11111b"

      function syncFromMain() {
        if (!root.editing || !root.main || root.main.barEditCursor < 0)
          return;
        cursorPosition = root.main.barEditCursor;
        if (root.main.barEditSelStart !== root.main.barEditSelEnd)
          select(root.main.barEditSelStart, root.main.barEditSelEnd);
        else
          deselect();
      }

      // Text binding updates reset the local caret and clear the selection, so every
      // change reapplies both from the capture input's mirrored state.
      onTextChanged: syncFromMain()
      onVisibleChanged: syncFromMain()

      Connections {
        target: root.main
        enabled: root.editing

        function onEditOpenChanged() {
          mirrorInput.syncFromMain();
        }

        function onBarEditCursorChanged() {
          mirrorInput.syncFromMain();
        }

        function onBarEditSelStartChanged() {
          mirrorInput.syncFromMain();
        }

        function onBarEditSelEndChanged() {
          mirrorInput.syncFromMain();
        }
      }
    }
  }

  MouseArea {
    id: hoverArea
    anchors.fill: parent
    visible: !root.editing
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    onClicked: ev => {
      if (!root.main || !root.mySet)
        return;
      if (ev.button === Qt.RightButton) {
        root.main.startBarRename(root.myKey);
        return;
      }
      // Same gesture as the overview strip pill, on the surface you can always see:
      // middle-click closes the workspace this capsule names. It can only ever mean the
      // ACTIVE workspace of THIS screen's set, because that is the only one the capsule
      // shows, which is also why closing an active workspace has to be allowed -
      // refusing it would make this gesture dead on the bar. Guarded on a non-empty
      // label so a middle-click during the parking output's settle does nothing rather
      // than closing "".
      if (ev.button === Qt.MiddleButton) {
        if (root.mySet.activeLabel !== "")
          root.main.closeDesktop(root.mySet.activeLabel, root.myKey);
        return;
      }
      Niri.dispatch(["toggle-overview"]);
    }
    onWheel: ev => {
      if (root.main)
        root.main.stepIn(root.myKey, ev.angleDelta.y < 0 ? 1 : -1);
    }
  }
}
