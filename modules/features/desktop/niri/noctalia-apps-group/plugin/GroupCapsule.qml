// The shared pill shape for QML apps group members. One source file, owned by
// noctalia-apps-group/, which symlinks it into every member's plugin directory —
// a Noctalia plugin can only resolve QML types from its own directory, so the link
// is what lets seven plugins share one implementation.
//
// Each member's BarWidget draws the standard capsule Rectangle, so seven adjacent
// members read as seven separate circles when the point of the group is to read as
// ONE thing, the way the Tray draws a single capsule behind however many programs
// show an icon. Dropped inside a member's capsule Rectangle, this item reshapes it:
// the corners facing an in-group neighbour go square, and a filler rectangle
// bridges the bar's widget gap on that side, so the run renders as one continuous
// pill while every member keeps its own icon, status colors, tooltip and click.
// Hover still tints only the hovered member's segment, which is what shows where
// one member ends and the next begins.
//
// Membership is the same seven ids as groupIds in noctalia-apps-group.nix; keep the
// two lists in step. Neighbourhood comes from the per-screen widget list the bar
// itself renders (Settings.getBarWidgetsForScreen), looked up by id rather than by
// the loader's index so a reorder cannot leave a stale index behind. A solo member
// (dragged out of the run mid-session, or with no member beside it) keeps all four
// corners round: exactly the stock capsule, nothing drawn.
//
// Horizontal bars only, deliberately: the seams bridge left/right, matching the top
// bar this config pins. A nonzero capsule border would still stroke the internal
// seams; the theme runs borderless capsules, so nothing is drawn there today.
import QtQuick
import qs.Commons

Item {
  id: shaper

  required property string widgetId
  required property string section
  property string screenName: ""

  // Keep in step with groupIds in noctalia-apps-group.nix.
  readonly property var memberIds: ["plugin:sc-airlock", "plugin:sc-disk-manager", "plugin:sc-display-manager", "plugin:sc-nixos-manager", "plugin:sc-wslayout", "plugin:sc-backup-status", "plugin:sc-colorpicker-status"]

  readonly property var sectionIds: {
    const widgets = Settings.getBarWidgetsForScreen(screenName);
    const list = (widgets && widgets[section]) || [];
    return list.map(w => w.id || "");
  }
  readonly property int myIndex: sectionIds.indexOf(widgetId)

  function isMember(i) {
    return i >= 0 && i < sectionIds.length && memberIds.indexOf(sectionIds[i]) >= 0;
  }

  readonly property bool joinLeft: isMember(myIndex) && isMember(myIndex - 1)
  readonly property bool joinRight: isMember(myIndex) && isMember(myIndex + 1)
  readonly property bool joined: joinLeft || joinRight

  readonly property real capsuleH: Style.getCapsuleHeightForScreen(screenName)

  // The bar's gap between widget slots, painted below by exactly ONE member per
  // gap. capsuleColor is translucent, so any overlap — two members each painting
  // half, or a filler bleeding into a neighbour's slot — stacks alpha into a
  // visible seam line, which is precisely the separator this file must not draw.
  readonly property real seam: Settings.data.bar.widgetSpacing || 0

  anchors.fill: parent

  // Joined members adopt the TRAY's geometry, so the two app groups read equally
  // dense: the tray packs square cells of capsuleHeight with zero spacing and
  // marginM of breathing at the capsule's ends (noctalia-tray-group's padding
  // patch). A member's visual cell here is its slot plus the painted gap, so an
  // interior member takes capsuleHeight minus the gap it fills, and a joinless
  // side of an end member adds the marginM cap breathing instead. Solo, the
  // binding deactivates and the widget's own icon-plus-margins width returns.
  Binding {
    target: shaper.parent
    property: "implicitWidth"
    when: shaper.joined
    restoreMode: Binding.RestoreBindingOrValue
    value: shaper.parent.visible ? shaper.capsuleH + (shaper.joinLeft ? 0 : Style.marginM) + (shaper.joinRight ? -shaper.seam : Style.marginM) : 0
  }

  // Square the joined corners by Binding rather than by editing the widget's own
  // radius line, so a member's BarWidget stays one GroupCapsule element away from
  // stock. An unjoined side binds back to the widget's uniform radius, which is
  // what an unset per-corner radius would have used anyway.
  Binding {
    target: shaper.parent
    property: "topLeftRadius"
    value: shaper.joinLeft ? 0 : shaper.parent.radius
  }
  Binding {
    target: shaper.parent
    property: "bottomLeftRadius"
    value: shaper.joinLeft ? 0 : shaper.parent.radius
  }
  Binding {
    target: shaper.parent
    property: "topRightRadius"
    value: shaper.joinRight ? 0 : shaper.parent.radius
  }
  Binding {
    target: shaper.parent
    property: "bottomRightRadius"
    value: shaper.joinRight ? 0 : shaper.parent.radius
  }

  // The gap filler: the left member of each joined pair paints the whole gap to
  // its right, [width, width + spacing), ending exactly where the neighbour's slot
  // begins. Plain capsuleColor on purpose: the hovered member's segment tints, the
  // seams do not.
  Rectangle {
    visible: shaper.joinRight
    x: parent.width
    width: shaper.seam
    height: parent.height
    color: Style.capsuleColor
  }
}
