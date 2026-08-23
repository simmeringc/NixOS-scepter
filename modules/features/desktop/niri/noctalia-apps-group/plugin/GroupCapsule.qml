// The shared pill shape for QML apps group members. One source file, owned by
// noctalia-apps-group/, which symlinks it into every member's plugin directory —
// a Noctalia plugin can only resolve QML types from its own directory, so the link
// is what lets seven plugins share one implementation.
//
// Each member's BarWidget draws the standard capsule Rectangle, so seven adjacent
// members read as seven separate circles when the point of the group is to read as
// ONE thing, the way the Tray draws a single capsule behind however many programs
// show an icon. Dropped inside a member's capsule Rectangle, this item makes the
// run render as one continuous pill while every member keeps its own icon, status
// colors, tooltip and click.
//
// ONE RECTANGLE, PAINTED BY THE RUN'S HEAD. capsuleColor is translucent, and two
// translucent rectangles that share an edge cannot render seamlessly: any overlap
// stacks alpha into a dark line, and with the display at a fractional scale even
// exactly-abutting edges land on half device pixels, where antialiasing leaves a
// hairline at the boundary. Per-member painting is therefore unfixable at any
// coordinate math; the only seamless translucent pill is a single rectangle, which
// is also exactly how the Tray does it. So the head member (in the run, nothing
// joined to its left) paints the whole pill and every joined member's own capsule
// becomes transparent, hover tint included — the tray tints nothing on hover, and
// the tooltip plus pointer cursor remain the hover feedback. Later widgets in the
// row paint above the head's overflow, so their icons sit on the pill.
//
// GEOMETRY MATCHES THE TRAY, so the two app groups read equally dense: square
// cells of capsuleHeight (the tray packs those with zero spacing; here a member's
// cell is its layout slot plus the bar's widget gap), and marginM of breathing at
// the pill's two ends, mirroring noctalia-tray-group's padding patch. The icon is
// recentred in its visual cell, because a slot and its cell no longer share a
// midpoint. Solo — dragged out of the run mid-session, or with no member beside
// it — every binding deactivates and the stock capsule returns untouched.
//
// Membership is the same seven ids as groupIds in noctalia-apps-group.nix; keep
// the two lists in step. Neighbourhood comes from the per-screen widget list the
// bar itself renders (Settings.getBarWidgetsForScreen), looked up by id rather
// than by the loader's index so a reorder cannot leave a stale index behind.
// Adjacency is id-based, not visibility-based: a member that hides itself (a
// plugin whose daemon died) leaves the pill spanning its empty slot. Horizontal
// bars only, deliberately, matching the top bar this config pins.
import QtQuick
import qs.Commons

Item {
  id: shaper

  required property string widgetId
  required property string section
  property string screenName: ""

  // Keep in step with groupIds in noctalia-apps-group.nix.
  readonly property var memberIds: ["plugin:sc-security-manager", "plugin:sc-disk-manager", "plugin:sc-device-manager", "plugin:sc-nixos-manager", "plugin:sc-wslayout", "plugin:sc-backup-status", "plugin:sc-colorpicker-status"]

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
  readonly property bool runHead: joined && !joinLeft

  // Members in the run from this one to its tail; the head's count is the whole
  // run, which sizes the pill it paints.
  readonly property int runLength: {
    var n = 0;
    while (isMember(myIndex + n))
      n++;
    return n;
  }

  readonly property real capsuleH: Style.getCapsuleHeightForScreen(screenName)
  readonly property real seam: Settings.data.bar.widgetSpacing || 0
  readonly property real endPad: Style.marginM

  // Siblings found by scan — by id is impossible from a separate file. The icon is
  // the only sibling with an `icon` property, the MouseArea the only one with
  // `containsMouse` (read for the solo capsule's hover tint).
  readonly property Item iconItem: {
    const kids = parent ? parent.children : [];
    for (var i = 0; i < kids.length; i++) {
      const c = kids[i];
      if (c !== shaper && c.icon !== undefined)
        return c;
    }
    return null;
  }
  readonly property Item mouseItem: {
    const kids = parent ? parent.children : [];
    for (var i = 0; i < kids.length; i++) {
      const c = kids[i];
      if (c !== shaper && c.containsMouse !== undefined)
        return c;
    }
    return null;
  }

  anchors.fill: parent

  // The member's own root Rectangle never paints, in EITHER mode. The bar's loader
  // stretches every widget root to the full bar height for click area, so a root
  // that paints itself renders a bar-height capsule flush with the screen edge —
  // 6px taller than every stock capsule, which all paint an INNER rectangle at
  // capsuleHeight, centred. This file paints that inner rectangle instead: the
  // head's pill when joined, the solo capsule below when not. Joined members get
  // no hover tint, on purpose — the tray tints nothing on hover, and a per-member
  // tint inside the pill read as a foreign highlight; the tooltip and pointer
  // cursor stay the feedback. The solo capsule keeps the stock hover tint.
  Binding {
    target: shaper.parent
    property: "color"
    value: "transparent"
  }
  // A themed capsule outline (bar.showOutline) would still stroke the stretched
  // root's full-bar perimeter; the painted rectangles below carry any border.
  Binding {
    target: shaper.parent
    property: "border.width"
    value: 0
  }

  // An interior member takes a tray cell minus the gap beside it; a joinless side
  // of an end member adds the cap breathing instead.
  Binding {
    target: shaper.parent
    property: "implicitWidth"
    when: shaper.joined
    restoreMode: Binding.RestoreBindingOrValue
    value: shaper.parent.visible ? shaper.capsuleH + (shaper.joinLeft ? 0 : shaper.endPad) + (shaper.joinRight ? -shaper.seam : shaper.endPad) : 0
  }

  // Recentre the icon in its visual cell: the cell extends past the slot into the
  // gap (seam / 2 toward a joined right side) and excludes the end breathing
  // (endPad / 2 away from a joinless side).
  Binding {
    target: shaper.iconItem
    property: "anchors.horizontalCenterOffset"
    when: shaper.joined && shaper.iconItem !== null
    restoreMode: Binding.RestoreBindingOrValue
    value: ((shaper.joinRight ? shaper.seam : -shaper.endPad) + (shaper.joinLeft ? 0 : shaper.endPad)) / 2
  }

  // The pill, painted once for the whole run by its head: capsuleHeight tall and
  // vertically centred in the bar strip, exactly like a stock capsule. Declared
  // before the widget's icon in every member file (this element sits above the
  // root's fill and below its later children), so the icons ride on the pill.
  Rectangle {
    visible: shaper.runHead
    width: shaper.runLength * shaper.capsuleH + 2 * shaper.endPad
    height: shaper.capsuleH
    anchors.verticalCenter: parent.verticalCenter
    radius: Style.radiusL
    color: Style.capsuleColor
  }

  // The solo capsule: the stock look (size, centring, hover tint, border) for a
  // member outside any run, painted here because the root no longer paints.
  Rectangle {
    visible: !shaper.joined && shaper.parent.visible
    width: parent.width
    height: shaper.capsuleH
    anchors.verticalCenter: parent.verticalCenter
    radius: Style.radiusL
    color: shaper.mouseItem !== null && shaper.mouseItem.containsMouse ? Color.mHover : Style.capsuleColor
    border.color: Style.capsuleBorderColor
    border.width: Style.capsuleBorderWidth
  }
}
