// Privacy: who is holding the microphone or camera right now. Same signal as the bar
// dot, with the detail in the open.
import QtQuick
import qs
import qs.security

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  readonly property var priv: (SecurityStore.overview || {}).privacy || {}
  readonly property var mic: priv.mic || {}
  readonly property var cam: priv.cam || {}
  readonly property var ind: priv.indicator || {}
  // Absent is not the same as off. Before the indicator has been collected at all (an
  // older security-manager on PATH, or a degraded privacy section), the honest answer is
  // "unknown", not an accusation that the dot has stopped watching.
  readonly property bool indKnown: ind.watching !== undefined

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    // First: whether the dot is watching qualifies everything below it. Two green
    // cards mean much less if the thing that would have warned you is switched off,
    // so the meta-status leads and the live detail follows.
    Card {
      width: parent.width
      title: "Always-on indicator (Privacy Dot)"
      dotState: !indKnown ? "off" : (ind.watching ? "ok" : "warn")
      info: "privacy.dot"

      KVRow {
        k: "State"
        v: !indKnown ? "unknown" : (ind.watching ? "watching" : "not watching")
        vColor: !indKnown ? Theme.subtext : (ind.watching ? Theme.good : Theme.error)
      }
      KVRow {
        k: "Plugin"
        v: !indKnown ? "unknown" : (ind.enabled ? "enabled" : "disabled")
      }
      KVRow {
        k: "Files"
        v: !indKnown ? "unknown" : (ind.installed ? "present" : "missing")
      }
      KVRow {
        k: "Shell"
        v: ind.shell || "unknown"
      }
    }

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
