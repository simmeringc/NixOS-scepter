// System Settings theme: the design tokens, and every formatter any section shows a
// number through. Reads Noctalia's live color scheme from ~/.config/noctalia/colors.json,
// the same Material-token file the bar renders from, so the window matches the desktop
// including scheme changes; every token has a Gunmetal fallback so the window is never
// unstyled. Re-read on a slow timer, because schemes change rarely and a 60s lag on a
// recolor is invisible. This is the union of the five sibling themes the consolidation
// absorbed: token names and the scale are the suite's and must not diverge.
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

  // Derived surfaces. Selection and hover must not share the flat card color: that
  // makes the current sidebar item nearly invisible and disabled buttons unreadable.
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

  // Cards stop growing here. A key/value row stretched across a 1900px window put the
  // label and its value a hand's width apart, which read as broken tab spacing rather
  // than as a pair.
  readonly property int measure: 760
  // Label column inside a key/value row.
  readonly property int labelWidth: 172

  // Bytes are the native unit of the storage and nixos sections, and a number nobody
  // can read is worse than no number. Lives on Theme rather than in each page so every
  // section formats sizes identically. The TB branch matters: this machine has a 4 TB
  // disk, and "3725 GB" is a number you have to stop and divide.
  function bytes(n) {
    if (n === null || n === undefined)
      return "?";
    if (n >= 1099511627776)
      return (n / 1099511627776).toFixed(2) + " TB";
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

  // Power-on hours as something a person can weigh. A drive's age is the context every
  // other number on its card is read against: zero reallocated sectors means one thing at
  // 300 hours and another at 40,000.
  function duration(hours) {
    if (hours === null || hours === undefined)
      return "?";
    if (hours < 48)
      return hours + " hours";
    var days = Math.floor(hours / 24);
    if (days < 365)
      return days + " days";
    return (days / 365).toFixed(1) + " years  (" + hours.toLocaleString() + " hours)";
  }

  function temp(c) {
    return (c === null || c === undefined) ? "not reported" : c + " °C";
  }

  // Fill level is the one place where a color is computed from a number rather than
  // read from a verdict. The thresholds match the storage store's health grading so a
  // card and the sidebar dot can never disagree about the same disk.
  function pctColor(used, size) {
    if (!size)
      return subtext;
    var p = used / size;
    if (p > 0.95)
      return error;
    if (p > 0.85)
      return warn;
    return text;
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
