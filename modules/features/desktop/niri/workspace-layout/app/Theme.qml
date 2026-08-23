// Workspace Layout theme. Same contract as the rest of the app suite (the style
// guide in subsystems/app-design/quickshell/): read Noctalia's live color scheme
// (~/.config/noctalia/colors.json, the Material-token file the bar renders from) so
// this window matches the workspace, including scheme changes, with a Gunmetal
// fallback for every token so it is never unstyled. Re-read on a slow timer,
// because schemes change rarely and a 60s lag on a recolor is invisible.
//
// Token names and the scale are the suite's and must not diverge; the health
// colors are chosen, not tokens, so a red still tracks the scheme through mError
// while good/warn/off stay stable across recolors.
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
  id: root

  property var c: ({})

  function tok(name, fallback) {
    return (c && c[name]) ? c[name] : fallback;
  }

  readonly property color bg: tok("mSurface", "#2a3439")
  readonly property color bgDeep: tok("mShadow", "#0d1113")
  readonly property color card: tok("mSurfaceVariant", "#343f45")
  readonly property color text: tok("mOnSurface", "#e6eaec")
  readonly property color subtext: tok("mOnSurfaceVariant", "#b6c1c6")
  readonly property color outline: tok("mOutline", "#4a5a62")
  readonly property color accent: tok("mPrimary", "#daa520")
  readonly property color onAccent: tok("mOnPrimary", "#1b2327")
  readonly property color hover: tok("mHover", "#9fb4bd")
  readonly property color error: tok("mError", "#ff4d5e")

  readonly property color cardHi: Qt.lighter(card, 1.18)
  readonly property color selection: Qt.rgba(accent.r, accent.g, accent.b, 0.16)
  readonly property color disabledText: Qt.rgba(subtext.r, subtext.g, subtext.b, 0.55)
  readonly property color disabledFill: Qt.darker(card, 1.15)

  readonly property color good: "#6fbf73"
  readonly property color warn: "#e0a63c"
  readonly property color off: "#6a777d"

  // A parked lane lives on the virtual output and is not on any screen right now.
  // Rendered as a wash rather than a color of its own: it is the same lane, just
  // out of sight, and giving it its own hue would read as a different KIND of thing.
  readonly property color parked: Qt.rgba(subtext.r, subtext.g, subtext.b, 0.10)

  readonly property int pad: 14
  readonly property int padS: 8
  readonly property int radius: 10
  readonly property int fontS: 11
  readonly property int fontM: 13
  readonly property int fontL: 16
  readonly property int fontXL: 20
  readonly property int measure: 760
  readonly property int labelWidth: 172

  Process {
    id: reader
    command: ["sh", "-c", "cat \"$HOME/.config/noctalia/colors.json\" 2>/dev/null || echo '{}'"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.c = JSON.parse(this.text);
        } catch (e) {}
      }
    }
  }

  Timer {
    interval: 60 * 1000
    repeat: true
    running: true
    onTriggered: reader.running = true
  }

  Component.onCompleted: reader.running = true
}
