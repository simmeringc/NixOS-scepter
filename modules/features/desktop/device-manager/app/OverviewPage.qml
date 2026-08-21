// Overview: every output as a card, the page that answers "what is going on" in one
// look. Identity from the compositor, the hardware's opinion beside it where they can
// disagree (a connector "connected" with zero EDID bytes is a forced connector with
// no sink), and the health story per output.
import QtQuick
import qs

Flickable {
  id: page
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  contentHeight: col.implicitHeight + Theme.pad

  Column {
    id: col
    width: parent.width
    spacing: Theme.pad

    Text {
      text: "Outputs"
      color: Theme.text
      font.pointSize: Theme.fontXL
      font.bold: true
    }

    Card {
      title: "No outputs"
      visible: Store.outputList().length === 0
      width: parent.width
      Text {
        text: (Store.overview.outputs && !Store.overview.outputs.available) ? ("Not collected: " + Store.overview.outputs.reason) : "Waiting for the first snapshot."
        color: Theme.subtext
        font.pointSize: Theme.fontM
      }
    }

    // What is currently modifying the picture, which is state a person changes by hand
    // and then forgets. The Color page carries the dials and the full layer story.
    Card {
      id: screen
      title: "Screen"
      dotState: Store.health("color")
      info: "color.stack"
      width: parent.width
      readonly property var w: Store.overview.warmth || {}
      readonly property var c: Store.overview.color || {}
      visible: screen.w.available !== undefined || screen.c.available !== undefined

      KVRow {
        k: "Warm layer"
        v: {
          if (screen.w.available === undefined)
            return "not collected yet";
          if (screen.w.engine === "gamma-hold")
            return "gamma-hold " + ((screen.w.multipliers || {}).red || "?") + " / " + ((screen.w.multipliers || {}).green || "?") + " / " + ((screen.w.multipliers || {}).blue || "?") + (screen.w.atReference ? "  (the measured white)" : "  (moved off the measured white)");
          if (screen.w.engine === "night-light")
            return "night light, " + (screen.w.temp || "?") + "K in";
          return "off - no warmth, the calibrated base alone";
        }
        vColor: screen.w.requested !== screen.w.engine ? Theme.warn : Theme.text
      }
      KVRow {
        k: "Calibration"
        v: screen.c.effective === "clamp" ? "sRGB clamp on" : (screen.c.effective || "not collected yet")
        vColor: screen.c.effective === "clamp" ? Theme.text : Theme.warn
      }
    }

    // The rest of the periphery in one glance; each row's page carries the controls.
    Card {
      id: beyond
      title: "Beyond the glass"
      width: parent.width
      readonly property var au: Store.overview.audio || {}
      readonly property var mi: Store.overview.mic || {}
      readonly property var bt: Store.overview.bluetooth || {}
      readonly property var st: Store.overview.streaming || {}
      readonly property var defSink: (au.sinks || []).find(s => s.default) || null
      readonly property var micCap: (mi.capture || {}).mic || {}
      visible: au.available !== undefined || bt.available !== undefined

      KVRow {
        k: "Sound"
        v: beyond.defSink ? (beyond.defSink.name + " at " + Math.round(beyond.defSink.volume * 100) + "%" + (beyond.defSink.muted ? ", muted" : "")) : (beyond.au.available === false ? "PipeWire not answering" : "no default sink")
        vColor: beyond.au.available === false ? Theme.error : Theme.text
      }
      KVRow {
        k: "Microphone"
        v: beyond.micCap.active ? ("capturing: " + ((beyond.micCap.apps || []).join(", ") || "unnamed app")) : "nothing listening"
        vColor: beyond.micCap.active ? Theme.warn : Theme.text
      }
      KVRow {
        k: "Bluetooth"
        v: {
          if (!beyond.bt.adapter)
            return "no adapter";
          if (!beyond.bt.adapter.powered)
            return "radio off";
          var conn = (beyond.bt.devices || []).filter(d => d.connected);
          return conn.length > 0 ? ("on, connected: " + conn.map(d => d.name).join(", ")) : "on, nothing connected";
        }
      }
      KVRow {
        k: "Streaming"
        v: ((beyond.st.session || {}).active ? "session live" : "idle") + " (" + (beyond.st.mode || "?") + ")"
        vColor: (beyond.st.session || {}).active ? Theme.good : Theme.text
      }
    }

    Repeater {
      model: Store.outputList()
      delegate: Card {
        id: card
        required property var modelData
        readonly property var drmRow: {
          // endsWith, not indexOf: connector names are "cardN-<output>", and a
          // substring match is one eDP-style name away from a false hit.
          var l = ((Store.overview.drm || {}).list) || [];
          var suffix = "-" + modelData.name;
          for (var i = 0; i < l.length; i++)
            if (l[i].connector.slice(-suffix.length) === suffix)
              return l[i];
          return null;
        }
        width: parent.width
        title: (modelData.make !== "Unknown" ? (modelData.make + " " + modelData.model) : "No EDID") + " (" + modelData.name + ")"
        dotState: modelData.role === "unknown" ? "warn" : modelData.fallback ? "warn" : "ok"
        info: modelData.fallback ? "outputs.fallback" : "outputs.roles"

        KVRow {
          k: "Role"
          v: modelData.role === "unknown" ? "unknown - this machine has no decision for this display" : modelData.role
          vColor: modelData.role === "unknown" ? Theme.warn : Theme.text
          info: "outputs.roles"
        }
        KVRow {
          k: "Mode"
          v: Store.fmtMode(modelData) + (modelData.fallback ? "  (no-EDID fallback; the real mode needs a sink)" : "")
          vColor: modelData.fallback ? Theme.warn : Theme.text
        }
        KVRow {
          k: "Logical"
          v: Store.fmtLogical(modelData)
        }
        KVRow {
          k: "Hardware"
          v: card.drmRow ? (card.drmRow.status + ", EDID " + (card.drmRow.edidBytes > 0 ? card.drmRow.edidBytes + " bytes" : "absent")) : "connector not matched"
          info: "outputs.fallback"
        }
        KVRow {
          k: "VRR"
          v: modelData.vrr ? "enabled" : "off"
        }
      }
    }
  }
}
