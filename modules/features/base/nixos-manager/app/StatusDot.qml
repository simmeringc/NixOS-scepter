// Small health dot: ok/warn/bad/off -> themed color. Used in the sidebar and in cards.
import QtQuick
import qs

Rectangle {
  property string state_: "off"
  width: 9
  height: 9
  radius: 4.5
  color: state_ === "bad" ? Theme.error : state_ === "warn" ? Theme.warn : state_ === "ok" ? Theme.good : Theme.off
}
