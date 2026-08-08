// niri-desktops: macOS-Spaces-style "desktops" on top of niri's single vertical workspace
// strip. A desktop is a contiguous group of workspace lanes anchored by a named workspace
// whose name starts with "desk:" (declared in config.kdl, so config.kdl stays the single
// source of truth). A desktop runs from its anchor down to the workspace above the next
// anchor; lanes above the first anchor (the thunderbird mail row) belong to the first
// desktop. Named workspaces persist when empty, so a desktop can never vanish.
//
// The plugin tracks the last-focused lane per desktop (so switching returns where you were),
// exposes IPC for the config.kdl keybinds (switchTo/next/prev/moveColumnTo/newLane), and
// shows a clickable pill-switcher strip under the top bar whenever the niri overview is
// open (CompositorService.overviewActive, fed by niri's OverviewOpenedOrClosed event).
//
// State is recomputed from CompositorService.workspaces on every change, so a Noctalia
// restart only loses the per-desktop "last focused lane" memory (switching then lands on
// the desktop's anchor). Membership is purely positional and always recoverable.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Niri
import qs.Commons
import qs.Services.Compositor
import qs.Widgets

Item {
  id: root
  property var pluginApi: null

  // A workspace named "desk:<label>" starts a desktop. The label after the prefix is what
  // the switcher shows (numeric labels render as "Desktop N").
  readonly property string anchorPrefix: "desk:"

  // Focused output's workspaces sorted by idx (niri idx is 1-based per output).
  property var strip: []
  // Computed desktops in strip order: [{label, anchorName, startIdx, endIdx, lanes}].
  property var desktops: []
  // Index into desktops of the desktop containing the focused workspace, or -1.
  property int activeIndex: -1
  // anchorName -> workspace id last focused inside that desktop. Soft state: if the id is
  // gone (lane closed) switching falls back to the desktop's anchor.
  property var lastFocused: ({})

  Component.onCompleted: recompute()

  Connections {
    target: CompositorService
    function onWorkspaceChanged() {
      root.recompute();
    }
  }

  function recompute() {
    const model = CompositorService.workspaces;
    var all = [];
    for (var i = 0; i < model.count; i++) {
      const ws = model.get(i);
      all.push({
                 "id": ws.id,
                 "idx": ws.idx,
                 "name": ws.name || "",
                 "output": ws.output,
                 "isFocused": ws.isFocused,
                 "isOccupied": ws.isOccupied
               });
    }

    // Desktops live on the output holding keyboard focus. This machine is single-monitor;
    // on a multi-output setup only the focused output's strip is grouped (the others keep
    // plain niri workspaces until an anchor lands there).
    var focusedOutput = null;
    for (var f = 0; f < all.length; f++) {
      if (all[f].isFocused) {
        focusedOutput = all[f].output;
        break;
      }
    }
    if (focusedOutput === null && all.length > 0)
      focusedOutput = all[0].output;

    var newStrip = all.filter(w => w.output === focusedOutput);
    newStrip.sort((a, b) => a.idx - b.idx);

    var anchors = newStrip.filter(w => w.name.startsWith(anchorPrefix));
    if (anchors.length === 0) {
      strip = newStrip;
      desktops = [];
      activeIndex = -1;
      return;
    }

    // niri keeps one empty unnamed workspace at the strip bottom; exclude it from the
    // visible lane count (it is the compositor's spare, not a lane the user made).
    var spareId = -1;
    const bottom = newStrip[newStrip.length - 1];
    if (bottom.name === "" && !bottom.isOccupied)
      spareId = bottom.id;

    var result = [];
    for (var d = 0; d < anchors.length; d++) {
      const startIdx = (d === 0) ? newStrip[0].idx : anchors[d].idx;
      const endIdx = (d + 1 < anchors.length) ? anchors[d + 1].idx - 1 : newStrip[newStrip.length - 1].idx;
      var lanes = 0;
      for (var w = 0; w < newStrip.length; w++) {
        if (newStrip[w].idx >= startIdx && newStrip[w].idx <= endIdx && newStrip[w].id !== spareId)
          lanes++;
      }
      result.push({
                    "label": anchors[d].name.slice(anchorPrefix.length),
                    "anchorName": anchors[d].name,
                    "startIdx": startIdx,
                    "endIdx": endIdx,
                    "lanes": lanes
                  });
    }

    var act = -1;
    for (var s = 0; s < newStrip.length; s++) {
      if (!newStrip[s].isFocused)
        continue;
      for (var r = 0; r < result.length; r++) {
        if (newStrip[s].idx >= result[r].startIdx && newStrip[s].idx <= result[r].endIdx) {
          act = r;
          // Remember where we are so switching back lands on this lane, not the anchor.
          var lf = lastFocused;
          lf[result[r].anchorName] = newStrip[s].id;
          lastFocused = lf;
          break;
        }
      }
      break;
    }

    strip = newStrip;
    desktops = result;
    activeIndex = act;
  }

  // Resolve the workspace to land on for desktop d: its last-focused lane if that lane
  // still exists inside the desktop, else the anchor. Returns a focus-workspace reference
  // (idx as string, or the anchor name).
  function targetRef(d) {
    const desk = desktops[d];
    const lfId = lastFocused[desk.anchorName];
    if (lfId !== undefined) {
      for (var i = 0; i < strip.length; i++) {
        const ws = strip[i];
        if (ws.id === lfId && ws.idx >= desk.startIdx && ws.idx <= desk.endIdx)
          return String(ws.idx);
      }
    }
    return desk.anchorName;
  }

  function switchToIndex(d) {
    if (d < 0 || d >= desktops.length || d === activeIndex)
      return;
    Niri.dispatch(["focus-workspace", targetRef(d)]);
  }

  function step(delta) {
    if (desktops.length === 0)
      return;
    const cur = activeIndex >= 0 ? activeIndex : 0;
    switchToIndex(((cur + delta) % desktops.length + desktops.length) % desktops.length);
  }

  function moveColumnToIndex(d) {
    if (d < 0 || d >= desktops.length || d === activeIndex)
      return;
    // Focus follows the column (niri default), so the active desktop switches too and
    // recompute() records the target lane as that desktop's last-focused.
    Niri.dispatch(["move-column-to-workspace", targetRef(d)]);
  }

  // Open a fresh lane inside the active desktop. niri only spawns new workspaces at the
  // strip bottom (its guaranteed empty spare), so: focus the spare, then pull it up into
  // this desktop's region. An empty unnamed workspace survives off-bottom only while
  // focused, which is exactly niri's native "leave and it evaporates" behavior.
  function newLane() {
    if (activeIndex < 0 || strip.length === 0)
      return;
    const desk = desktops[activeIndex];
    const bottom = strip[strip.length - 1];
    if (bottom.idx >= desk.startIdx && bottom.idx <= desk.endIdx) {
      // Active desktop is the last one: the spare already belongs to it.
      Niri.dispatch(["focus-workspace", String(bottom.idx)]);
      return;
    }
    Niri.dispatch(["focus-workspace", String(bottom.idx)]);
    Niri.dispatch(["move-workspace-to-index", "--reference", String(bottom.idx), String(desk.endIdx + 1)]);
  }

  function displayLabel(desk) {
    const base = /^\d+$/.test(desk.label) ? "Desktop " + desk.label : desk.label;
    return base + "  ·  " + desk.lanes;
  }

  // Keybind surface (config.kdl spawns `noctalia-shell ipc call plugin:niri-desktops ...`).
  IpcHandler {
    target: "plugin:niri-desktops"

    function switchTo(desktop: string): void {
      root.switchToIndex(parseInt(desktop, 10) - 1);
    }

    function next(): void {
      root.step(1);
    }

    function prev(): void {
      root.step(-1);
    }

    function moveColumnTo(desktop: string): void {
      root.moveColumnToIndex(parseInt(desktop, 10) - 1);
    }

    function newLane(): void {
      root.newLane();
    }
  }

  // The switcher strip: a pill row that appears under the top bar while the overview is
  // open. Top-layer like the bar (top-layer surfaces stay visible and clickable in niri's
  // overview); anchored top-only so the compositor centers it, with exclusiveZone 0 so it
  // sits below the bar's reserved band without reserving space itself.
  Variants {
    model: Quickshell.screens

    delegate: PanelWindow {
      id: stripWindow

      required property ShellScreen modelData

      screen: modelData
      visible: CompositorService.overviewActive && root.desktops.length > 0
      color: "transparent"

      anchors.top: true
      margins.top: Style.marginM
      exclusionMode: ExclusionMode.Normal
      exclusiveZone: 0

      WlrLayershell.namespace: "noctalia-niri-desktops"
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      implicitWidth: capsule.implicitWidth
      implicitHeight: capsule.implicitHeight

      Rectangle {
        id: capsule
        implicitWidth: pillRow.implicitWidth + Style.margin2M
        implicitHeight: pillRow.implicitHeight + Style.margin2S
        radius: Style.radiusL
        color: Color.mSurface
        border.color: Color.mOutline
        border.width: 1

        Row {
          id: pillRow
          anchors.centerIn: parent
          spacing: Style.marginS

          Repeater {
            model: root.desktops

            delegate: Rectangle {
              id: pill

              required property var modelData
              required property int index

              readonly property bool isActive: index === root.activeIndex

              implicitWidth: pillLabel.implicitWidth + Style.margin2M
              implicitHeight: pillLabel.implicitHeight + Style.margin2S
              radius: Style.radiusL
              color: isActive ? Color.mPrimary : (pillMouse.containsMouse ? Color.mHover : Color.mSurfaceVariant)

              NText {
                id: pillLabel
                anchors.centerIn: parent
                text: root.displayLabel(pill.modelData)
                color: pill.isActive ? Color.mOnPrimary : (pillMouse.containsMouse ? Color.mOnHover : Color.mOnSurface)
              }

              MouseArea {
                id: pillMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  // Clicking is a decisive pick (macOS Mission Control style): switch and
                  // leave the overview. Keybind switches keep the overview as-is instead.
                  root.switchToIndex(pill.index);
                  Niri.dispatch(["close-overview"]);
                }
              }
            }
          }
        }
      }
    }
  }
}
