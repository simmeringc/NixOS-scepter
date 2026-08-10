// Privacy: who is holding the microphone or camera right now. Same signal as the bar
// dot, with the detail in the open.
import QtQuick
import qs

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  readonly property var priv: (Store.overview || {}).privacy || {}
  readonly property var mic: priv.mic || {}
  readonly property var cam: priv.cam || {}

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Microphone (PipeWire)"
      dotState: mic.active ? "warn" : "ok"
      info: "privacy.mic"

      KVRow {
        k: "State"
        v: mic.active ? "in use" : "idle"
        vColor: mic.active ? Theme.error : Theme.good
      }
      KVRow {
        k: "Held by"
        v: (mic.apps || []).join(", ") || "nothing"
      }
    }

    Card {
      width: parent.width
      title: "Camera (V4L2)"
      dotState: cam.active ? "warn" : "ok"
      info: "privacy.cam"

      KVRow {
        k: "State"
        v: cam.active ? "in use" : "idle"
        vColor: cam.active ? Theme.error : Theme.good
      }
      KVRow {
        k: "Held by"
        v: (cam.apps || []).join(", ") || "nothing"
      }
      Text {
        text: "There is no camera on this machine, so this detection path stays unverified until the travel laptop."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
        width: parent.width
      }
    }
  }
}
