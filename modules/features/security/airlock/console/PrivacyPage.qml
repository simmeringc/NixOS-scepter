// Privacy: the OverSight port's backend, full size. Who holds the mic or camera
// right now — same data as the bar dot, with the app names in the open.
import QtQuick
import qs

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true

  readonly property var priv: (Store.overview || {}).privacy || {}

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Microphone"
      dotState: (priv.mic || {}).active ? "warn" : "ok"

      KVRow {
        k: "State"
        v: (priv.mic || {}).active ? "LIVE" : "idle"
        vColor: (priv.mic || {}).active ? Theme.error : Theme.good
      }
      KVRow {
        k: "Held by"
        v: ((priv.mic || {}).apps || []).join(", ") || "—"
      }
    }

    Card {
      width: parent.width
      title: "Camera"
      dotState: (priv.cam || {}).active ? "warn" : "ok"

      KVRow {
        k: "State"
        v: (priv.cam || {}).active ? "LIVE" : "idle"
        vColor: (priv.cam || {}).active ? Theme.error : Theme.good
      }
      KVRow {
        k: "Held by"
        v: ((priv.cam || {}).apps || []).join(", ") || "—"
      }
      Text {
        text: "Mic truth comes from PipeWire stream state (RNNoise plumbing excluded); camera from held /dev/video* descriptors. No webcam on this box, so camera detection is unverified until the travel laptop."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
        width: parent.width
      }
    }
  }
}
