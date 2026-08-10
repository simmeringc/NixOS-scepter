// Airlock console theme. Reads Noctalia's live color scheme (~/.config/noctalia/
// colors.json, the same Material-token file the bar renders from) so the console
// matches the desktop exactly, including scheme changes; every token has a Gunmetal
// fallback so the window is never unstyled. Re-read on a slow timer: schemes change
// rarely and a 60s lag on a recolor is invisible.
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

  // Surfaces and text, straight from the Noctalia tokens.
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

  // Derived surfaces. Selection and hover used to be the same flat card colour, which
  // made the current sidebar item nearly invisible and disabled buttons unreadable.
  readonly property color cardHi: Qt.lighter(card, 1.18)
  readonly property color selection: Qt.rgba(accent.r, accent.g, accent.b, 0.16)
  // Disabled controls: dimmed but still legible. Opacity alone pushed the label into
  // the background and made buttons look like artefacts rather than controls.
  readonly property color disabledText: Qt.rgba(subtext.r, subtext.g, subtext.b, 0.55)
  readonly property color disabledFill: Qt.darker(card, 1.15)

  // Health palette (not Noctalia tokens; chosen to read against the dark surfaces).
  readonly property color good: "#6fbf73"
  readonly property color warn: "#e0a63c"
  readonly property color off: "#6a777d"

  readonly property int pad: 14
  readonly property int padS: 8
  readonly property int radius: 10
  readonly property int fontS: 11
  readonly property int fontM: 13
  readonly property int fontL: 16
  readonly property int fontXL: 20

  // Cards stop growing here. A key/value row stretched across a 1900px window put the
  // label and its value a hand's width apart, which read as broken tab spacing rather
  // than as a pair.
  readonly property int measure: 760
  // Label column inside a key/value row.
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
