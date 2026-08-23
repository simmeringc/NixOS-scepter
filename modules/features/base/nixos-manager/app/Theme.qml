// NixOS Manager theme. Reads Noctalia's live color scheme from ~/.config/noctalia/colors.json,
// the same Material-token file the bar renders from, so the window matches the desktop
// including scheme changes. Every token has a Gunmetal fallback so the window is never
// unstyled. Re-read on a slow timer: schemes change rarely and a 60s lag on a recolor is
// invisible.
//
// This file is a deliberate near-copy of Security Manager's Theme.qml. Per
// subsystems/app-design/quickshell/2026-08-17_style-guide.md the two applications share a vocabulary and
// not a library: token names and the scale MUST NOT diverge, because that is what makes the
// two windows read as one system, but neither app may import from the other.
//
// No opening brace appears above the pragma below. See 2026-08-17_style-guide.md.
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

  readonly property int pad: 14
  readonly property int padS: 8
  readonly property int radius: 10
  readonly property int fontS: 11
  readonly property int fontM: 13
  readonly property int fontL: 16
  readonly property int fontXL: 20

  readonly property int measure: 760
  readonly property int labelWidth: 172

  // Bytes are the native unit of everything on the Store page, and a number nobody can
  // read is worse than no number. Lives on Theme rather than in each page so the two
  // apps format sizes identically.
  function bytes(n) {
    if (n === null || n === undefined)
      return "?";
    if (n >= 1073741824)
      return (n / 1073741824).toFixed(n >= 10737418240 ? 0 : 1) + " GB";
    if (n >= 1048576)
      return Math.round(n / 1048576) + " MB";
    return Math.round(n / 1024) + " KB";
  }

  function ago(unixSeconds) {
    if (!unixSeconds)
      return "never";
    var days = Math.floor((Date.now() / 1000 - unixSeconds) / 86400);
    if (days < 1)
      return "today";
    if (days === 1)
      return "yesterday";
    return days + " days ago";
  }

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
