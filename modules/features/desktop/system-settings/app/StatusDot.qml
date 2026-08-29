// Small health dot: ok/warn/bad/off to a themed color. Used in the sidebar and cards.
// state_ carries the underscore because `state` belongs to QtQuick.Item.
import QtQuick
import qs

Rectangle {
  property string state_: "off"
  width: 9
  height: 9
  radius: 4.5
  color: state_ === "bad" ? Theme.error : state_ === "warn" ? Theme.warn : state_ === "ok" ? Theme.good : Theme.off
}
