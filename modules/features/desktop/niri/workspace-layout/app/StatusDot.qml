// 9px health dot, ported from the suite (style guide: health semantics must not
// diverge). state_ carries the underscore because `state` belongs to QtQuick.Item.
import QtQuick
import qs

Rectangle {
  property string state_: "off"
  width: 9
  height: 9
  radius: 4.5
  color: state_ === "ok" ? Theme.good : state_ === "warn" ? Theme.warn : state_ === "bad" ? Theme.error : Theme.off
}
