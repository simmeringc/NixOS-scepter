// workspace-layout: the bar half of the layout observer. Owns the data and the
// click-detail popup; BarWidget.qml draws the mini-map capsule.
//
// State comes from `wslayout show --json`, the same command the standalone console
// reads and the same one a person can run in a terminal. Nothing here parses niri
// directly: one definition of what the layout is, in the CLI, and two views of it.
//
// Refresh is event-driven with a slow safety net, the shape the privacy dot uses for
// PipeWire: `niri msg event-stream` fires on every layout change so the mini-map keeps
// up with a window being moved, and the 15s timer only covers the stream having died.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Widgets

Item {
  id: root
  property var pluginApi: null

  property var model: ({})
  property var presets: []
  property bool detailOpen: false
  property string notice: ""

  readonly property var desktops: (model && model.desktops) ? model.desktops : []
  readonly property var loose: (model && model.loose) ? model.loose : []

  // Every lane, desktop-grouped ones first, for the popup list.
  readonly property var allLanes: {
    var out = [];
    for (var i = 0; i < desktops.length; i++) {
      var lanes = desktops[i].lanes || [];
      for (var k = 0; k < lanes.length; k++)
        out.push(lanes[k]);
    }
    for (var j = 0; j < loose.length; j++)
      out.push(loose[j]);
    return out;
  }

  // The lane the bar mini-map draws: whichever one has focus. Falls back to the first
  // lane of the active desktop so the capsule is never blank just because focus is on
  // a layer surface (the launcher, a popup) rather than a window.
  readonly property var focusedLane: {
    for (var i = 0; i < allLanes.length; i++) {
      if (allLanes[i].focused === true)
        return allLanes[i];
    }
    for (var k = 0; k < desktops.length; k++) {
      if (desktops[k].active === true && (desktops[k].lanes || []).length > 0)
        return desktops[k].lanes[0];
    }
    return null;
  }

  readonly property var columns: (focusedLane && focusedLane.columns) ? focusedLane.columns : []
  readonly property int windowCount: focusedLane ? (focusedLane.count || 0) : 0

  readonly property string detail: {
    if (!focusedLane)
      return "no lane focused";
    var name = focusedLane.name ? focusedLane.name : ("lane " + focusedLane.idx);
    return name + "  ·  " + columns.length + (columns.length === 1 ? " column" : " columns")
      + "  ·  " + windowCount + (windowCount === 1 ? " window" : " windows")
      + "\nclick for lanes and presets";
  }

  // Column width weights for the mini-map. niri reports every window in a column at
  // the same width, so the first window answers for the column; 100 is the neutral
  // share for a window niri reported no size for (transient, mid-move).
  function colWeight(c) {
    if (!c || !c.windows || c.windows.length === 0)
      return 100;
    var w = c.windows[0].w;
    return (typeof w === "number" && w > 0) ? w : 100;
  }

  // Does this column hold the focused window? Drawn brighter in the mini-map, which
  // is what makes the capsule readable as "you are here" rather than a bar chart.
  function colFocused(c) {
    if (!c || !c.windows)
      return false;
    for (var i = 0; i < c.windows.length; i++) {
      if (c.windows[i].focused === true)
        return true;
    }
    return false;
  }

  function laneLabel(l) {
    if (!l)
      return "";
    return l.name ? String(l.name) : ("lane " + l.idx);
  }

  // ---- reads ----

  Process {
    id: reader
    command: ["wslayout", "show", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.model = JSON.parse(this.text);
        } catch (e)
        // Keep the last good model rather than blanking the bar on a torn read.
        {}
      }
    }
  }

  Process {
    id: lister
    command: ["wslayout", "list", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.presets = JSON.parse(this.text);
        } catch (e) {
          root.presets = [];
        }
      }
    }
  }

  function refresh() {
    if (!reader.running)
      reader.running = true;
    if (!lister.running)
      lister.running = true;
  }

  // ---- writes ----

  Process {
    id: runner
    running: false
    stdout: StdioCollector {
      onStreamFinished: root.notice = this.text.trim()
    }
    onExited: root.refresh()
  }

  function run(args) {
    runner.command = ["wslayout"].concat(args);
    runner.running = true;
  }

  function restore(name) {
    notice = "restoring " + name + "…";
    run(["restore", name]);
    detailOpen = false;
  }

  function captureQuick() {
    // Named by the clock, because a bar click has nowhere to type a name and
    // "layout-2145" is at least honest about what it is. Rename in the console.
    var d = new Date();
    var n = "bar-" + Qt.formatDateTime(d, "MMdd-hhmm");
    notice = "saved " + n;
    run(["capture", n]);
  }

  Process {
    id: guiRunner
    running: false
    command: ["wslayout", "gui"]
  }

  function openConsole() {
    guiRunner.running = true;
    detailOpen = false;
  }

  Process {
    id: focuser
    running: false
  }

  function focusLane(ref) {
    focuser.command = ["niri", "msg", "action", "focus-workspace", String(ref)];
    focuser.running = true;
    detailOpen = false;
  }

  // ---- refresh triggers ----

  Timer {
    id: debounce
    interval: 140
    repeat: false
    onTriggered: root.refresh()
  }

  Process {
    id: events
    running: true
    command: ["sh", "-c", "exec niri msg event-stream"]
    stdout: SplitParser {
      onRead: () => debounce.restart()
    }
  }

  Timer {
    interval: 15000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: {
      if (!events.running)
        events.running = true;
      root.refresh();
    }
  }

  // Auto-close the popup so it never sticks: it takes no keyboard focus, so there is
  // no Escape to dismiss it with. Same call the privacy dot's detail popup makes.
  Timer {
    id: detailTimer
    interval: 12000
    repeat: false
    onTriggered: root.detailOpen = false
  }
  onDetailOpenChanged: {
    if (detailOpen) {
      refresh();
      detailTimer.restart();
    } else {
      detailTimer.stop();
    }
  }

  // ---- the click-detail popup ----

  Variants {
    model: Quickshell.screens

    delegate: PanelWindow {
      required property ShellScreen modelData

      screen: modelData
      visible: root.detailOpen
      color: "transparent"

      anchors.top: true
      anchors.right: true
      margins.top: Style.marginM
      margins.right: Style.marginM
      exclusionMode: ExclusionMode.Normal
      exclusiveZone: 0

      WlrLayershell.namespace: "workspace-layout-detail"
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      implicitWidth: card.implicitWidth
      implicitHeight: card.implicitHeight

      Rectangle {
        id: card
        implicitWidth: 340
        implicitHeight: col.implicitHeight + Style.margin2M * 2
        radius: Style.radiusL
        color: Color.mSurface
        border.color: Color.mOutline
        border.width: 1

        Column {
          id: col
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.top: parent.top
          anchors.margins: Style.margin2M
          spacing: Style.marginS

          NText {
            text: "Lanes"
            font.weight: Font.Bold
            color: Color.mOnSurface
          }

          Repeater {
            model: root.allLanes

            delegate: Rectangle {
              required property var modelData
              width: parent.width
              implicitHeight: laneRow.implicitHeight + Style.marginS * 2
              radius: Style.radiusS
              color: laneHover.containsMouse ? Color.mHover : "transparent"

              Row {
                id: laneRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Style.marginS
                spacing: Style.marginS

                NText {
                  text: root.laneLabel(modelData)
                  color: modelData.focused ? Color.mPrimary : (laneHover.containsMouse ? Color.mOnHover : Color.mOnSurface)
                  width: 108
                  elide: Text.ElideRight
                  anchors.verticalCenter: parent.verticalCenter
                }

                // Same mini-map as the bar capsule, one row per lane.
                Row {
                  spacing: 2
                  anchors.verticalCenter: parent.verticalCenter

                  Repeater {
                    model: modelData.columns || []

                    delegate: Rectangle {
                      required property var modelData
                      width: Math.max(3, Math.min(22, root.colWeight(modelData) / 90))
                      height: 12
                      radius: 2
                      color: root.colFocused(modelData) ? Color.mPrimary : Color.mOnSurfaceVariant
                      opacity: root.colFocused(modelData) ? 1 : 0.55
                    }
                  }
                }

                NText {
                  text: (modelData.parked ? "parked · " : "") + (modelData.count || 0) + "w"
                  color: Color.mOnSurfaceVariant
                  pointSize: Style.fontSizeXS
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              MouseArea {
                id: laneHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.focusLane(modelData.name ? modelData.name : modelData.idx)
              }
            }
          }

          Rectangle {
            width: parent.width
            height: 1
            color: Color.mOutline
            visible: root.presets.length > 0
          }

          NText {
            text: "Presets"
            font.weight: Font.Bold
            color: Color.mOnSurface
            visible: root.presets.length > 0
          }

          Repeater {
            model: root.presets

            delegate: Rectangle {
              required property var modelData
              width: parent.width
              implicitHeight: presetRow.implicitHeight + Style.marginS * 2
              radius: Style.radiusS
              color: presetHover.containsMouse ? Color.mHover : "transparent"

              Row {
                id: presetRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Style.marginS
                spacing: Style.marginS

                NIcon {
                  icon: "restore"
                  color: presetHover.containsMouse ? Color.mOnHover : Color.mOnSurfaceVariant
                  anchors.verticalCenter: parent.verticalCenter
                }

                NText {
                  text: modelData.preset
                  color: presetHover.containsMouse ? Color.mOnHover : Color.mOnSurface
                  elide: Text.ElideRight
                  width: 170
                  anchors.verticalCenter: parent.verticalCenter
                }

                NText {
                  text: modelData.windows + "w"
                  color: Color.mOnSurfaceVariant
                  pointSize: Style.fontSizeXS
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              MouseArea {
                id: presetHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.restore(modelData.preset)
              }
            }
          }

          Rectangle {
            width: parent.width
            height: 1
            color: Color.mOutline
          }

          Row {
            width: parent.width
            spacing: Style.marginS

            Rectangle {
              implicitWidth: saveText.implicitWidth + Style.marginM * 2
              implicitHeight: saveText.implicitHeight + Style.marginS * 2
              radius: Style.radiusS
              color: saveHover.containsMouse ? Color.mHover : Color.mSurfaceVariant

              NText {
                id: saveText
                anchors.centerIn: parent
                text: "Save current"
                color: saveHover.containsMouse ? Color.mOnHover : Color.mOnSurface
                pointSize: Style.fontSizeXS
              }

              MouseArea {
                id: saveHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.captureQuick()
              }
            }

            Rectangle {
              implicitWidth: openText.implicitWidth + Style.marginM * 2
              implicitHeight: openText.implicitHeight + Style.marginS * 2
              radius: Style.radiusS
              color: openHover.containsMouse ? Color.mHover : Color.mSurfaceVariant

              NText {
                id: openText
                anchors.centerIn: parent
                text: "Open observer"
                color: openHover.containsMouse ? Color.mOnHover : Color.mOnSurface
                pointSize: Style.fontSizeXS
              }

              MouseArea {
                id: openHover
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.openConsole()
              }
            }
          }

          NText {
            visible: root.notice !== ""
            text: root.notice
            color: Color.mOnSurfaceVariant
            pointSize: Style.fontSizeXS
            width: parent.width
            elide: Text.ElideRight
          }
        }
      }
    }
  }
}
