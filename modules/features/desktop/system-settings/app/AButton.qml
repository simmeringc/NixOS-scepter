// Action button. Enablement is a courtesy; every real gate lives in the CLI the
// action spawns. A disabled button keeps a legible label and a visible fill: dimming
// it to a ghost made it read as a rendering artefact rather than as a control that is
// currently unavailable. Clicking one anyway opens its reason, so a dead click
// explains itself instead of doing nothing silently.
import QtQuick
import qs

Rectangle {
  id: root
  property string label: ""
  property bool enabled_: true
  property bool accent: false
  property bool danger: false
  // Tighter padding and smaller type for per-row actions, where the full-size button
  // would swallow the row.
  property bool compact: false
  // Shown in a modal when the control is unavailable and someone clicks it anyway.
  property string disabledReason: ""
  signal clicked

  width: t.implicitWidth + (compact ? Theme.padS * 2 : Theme.pad * 2)
  height: t.implicitHeight + (compact ? 5 : Theme.padS * 2)
  radius: Theme.radius - 2

  color: {
    if (!enabled_)
      return Theme.disabledFill;
    if (danger)
      return area.containsMouse ? Qt.lighter(Theme.error, 1.15) : Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.22);
    if (accent)
      return area.containsMouse ? Qt.lighter(Theme.accent, 1.1) : Theme.accent;
    return area.containsMouse ? Theme.cardHi : Qt.lighter(Theme.card, 1.08);
  }

  border.width: 1
  border.color: {
    if (!enabled_)
      return Qt.rgba(Theme.outline.r, Theme.outline.g, Theme.outline.b, 0.5);
    if (danger)
      return Theme.error;
    if (accent)
      return "transparent";
    return Theme.outline;
  }

  Text {
    id: t
    anchors.centerIn: parent
    text: root.label
    color: !root.enabled_ ? Theme.disabledText : root.accent ? Theme.onAccent : root.danger ? Theme.error : Theme.text
    font.pointSize: root.compact ? Theme.fontS : Theme.fontM
  }

  MouseArea {
    id: area
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: root.enabled_ ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: {
      if (root.enabled_)
        root.clicked();
      else if (root.disabledReason !== "")
        Modals.inline(root.label + " is unavailable", root.disabledReason);
    }
  }
}
