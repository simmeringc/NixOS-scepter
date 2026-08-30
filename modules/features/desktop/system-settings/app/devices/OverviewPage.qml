// Devices overview: the whole periphery in one look, laid out in the section's own
// nav order and under the nav's own group labels. One rule decides everything on this
// page:
//
//   a card appears where its page appears in the nav, and carries the same dot.
//
// So VIDEO reads displays (Layout) -> Screen (Color) -> Typography -> Streaming, AUDIO
// reads Output then Input, BLUETOOTH reads Devices, and a card's dot is
// `DeviceStore.health(<nav key>)` - the identical call the section rollup makes. A dot
// here and a dot in the rollup can then never tell different stories, and finding the
// page that owns a card is reading downward.
//
// The display cards are the exception to "one card per page": outputs are the reason
// the section exists, so each gets its own card with the hardware's opinion beside the
// compositor's (a connector "connected" with zero EDID bytes is a forced connector with
// no sink). Their order is DeviceStore.outputList(): primary, stream, unknown, parking.
//
// Brightness has no card. Its read is a real I2C transaction that must never fire on a
// page that opens by default (design doc D2 cost note), and a permanent "not read yet"
// row is worse than an honest gap.
import QtQuick
import qs
import qs.devices

Flickable {
  id: page
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  contentHeight: col.implicitHeight + Theme.pad

  readonly property var au: DeviceStore.overview.audio || {}
  readonly property var mi: DeviceStore.overview.mic || {}
  readonly property var bt: DeviceStore.overview.bluetooth || {}
  readonly property var st: DeviceStore.overview.streaming || {}

  // The nav's group label, repeated on the page so the two read as one layout.
  component SectionLabel: Text {
    color: Theme.off
    font.pointSize: Theme.fontS
    font.bold: true
    font.letterSpacing: 1
    topPadding: Theme.padS
  }

  Column {
    id: col
    width: parent.width
    spacing: Theme.pad

    Text {
      text: "Overview"
      color: Theme.text
      font.pointSize: Theme.fontXL
      font.bold: true
    }

    // ---- VIDEO ---------------------------------------------------------------------

    SectionLabel {
      text: "VIDEO"
    }

    Card {
      title: "No outputs"
      visible: DeviceStore.outputList().length === 0
      dotState: DeviceStore.health("layout")
      width: parent.width
      Text {
        text: (DeviceStore.overview.outputs && !DeviceStore.overview.outputs.available) ? ("Not collected: " + DeviceStore.overview.outputs.reason) : "Waiting for the first snapshot."
        color: Theme.subtext
        font.pointSize: Theme.fontM
      }
    }

    Repeater {
      model: DeviceStore.outputList()
      delegate: Card {
        id: card
        required property var modelData
        readonly property var drmRow: {
          // endsWith, not indexOf: connector names are "cardN-<output>", and a
          // substring match is one eDP-style name away from a false hit.
          var l = ((DeviceStore.overview.drm || {}).list) || [];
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
          v: DeviceStore.fmtMode(modelData) + (modelData.fallback ? "  (no-EDID fallback; the real mode needs a sink)" : "")
          vColor: modelData.fallback ? Theme.warn : Theme.text
        }
        KVRow {
          k: "Logical"
          v: DeviceStore.fmtLogical(modelData)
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

    // What is currently modifying the picture, which is state a person changes by hand
    // and then forgets. The Color page carries the dials and the full layer story.
    Card {
      id: screen
      title: "Screen"
      dotState: DeviceStore.health("color")
      info: "color.stack"
      width: parent.width
      readonly property var w: DeviceStore.overview.warmth || {}
      readonly property var c: DeviceStore.overview.color || {}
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

    // Typography earns a card by the same rule as the rest: it is a nav page and it is in
    // the health rollup, so leaving it off would let the rollup dot go amber with nothing
    // on this page saying why. The Brightness exception does not apply - its section is
    // read once at store start and is already here for free.
    Card {
      id: typo
      title: "Typography"
      dotState: DeviceStore.health("typography")
      info: "typography.rasterisation"
      width: parent.width
      readonly property var t: DeviceStore.overview.typography || {}
      readonly property var stem: typo.t.stemDarkening || {}
      readonly property var misplaced: (typo.t.aliases || []).filter(a => !a.ok)
      visible: typo.t.available !== undefined

      KVRow {
        k: "Rendering"
        v: {
          if (!typo.t.rendering)
            return "not collected yet";
          var r = typo.t.rendering;
          return (r.antialias ? (r.rgba === "none" ? "grayscale" : "subpixel " + r.rgba) : "no antialiasing") + ", " + (r.hinting ? r.hintstyle : "no hinting") + ", stem darkening " + (typo.stem.on ? "on" : "off");
        }
        vColor: typo.stem.drift ? Theme.warn : Theme.text
      }
      KVRow {
        k: "Substitution"
        // Per-row, because the card's own topic explains how text is drawn and this row is
        // about which font is drawn - two different questions under one dot.
        info: "typography.substitution"
        v: {
          var n = (typo.t.aliases || []).length;
          if (n === 0)
            return "no placements read";
          return typo.misplaced.length === 0 ? (n + " of " + n + " families resolve as declared") : (typo.misplaced.length + " of " + n + " not resolving as declared");
        }
        vColor: typo.misplaced.length > 0 ? Theme.warn : Theme.text
      }
      KVRow {
        // !! because stem is an empty object until the read lands, so drift is undefined
        // and QML refuses to assign undefined to a bool. Static checks do not catch this;
        // the app warns at runtime and the row silently never appears.
        visible: !!typo.stem.drift
        k: "Session"
        v: "predates the configuration - log out and back in"
        vColor: Theme.warn
        wrap: true
      }
    }

    // Streaming sits in VIDEO, where its page does: it duplicates an output, and the
    // output it duplicates is the fact worth carrying (the mirror-versus-dedicated
    // switch is the whole pairing runbook).
    Card {
      title: "Streaming"
      dotState: DeviceStore.health("streaming")
      info: "streaming.mode"
      width: parent.width
      visible: page.st.available !== undefined

      KVRow {
        k: "Session"
        v: (page.st.session || {}).active ? ("live since " + ((page.st.session || {}).since || "?")) : "idle, no client connected"
        vColor: (page.st.session || {}).active ? Theme.good : Theme.text
      }
      KVRow {
        k: "Streams"
        v: {
          var conf = (page.st.conf || {}).output || "";
          if (page.st.mode === "mirror")
            return conf + " (mirror of the primary)";
          if (page.st.mode === "dedicated")
            return conf + " (dedicated desktop)";
          if (page.st.mode === "unset")
            return "no output set in the conf";
          return conf + " (not one of the two known modes)";
        }
        vColor: page.st.mode === "mirror" || page.st.mode === "dedicated" ? Theme.text : Theme.warn
      }
      KVRow {
        k: "Service"
        v: ((page.st.service || {}).ActiveState || "not collected") + " / " + ((page.st.service || {}).SubState || "?")
        vColor: (page.st.service || {}).ActiveState === "active" ? Theme.text : Theme.warn
        info: "streaming.trap"
      }
    }

    // ---- AUDIO ---------------------------------------------------------------------

    SectionLabel {
      text: "AUDIO"
    }

    // Two cards, not one: sinks and sources are two independent defaults that fail
    // independently, and the nav splits them the same way.
    Card {
      id: sound
      title: "Output"
      dotState: DeviceStore.health("sound")
      info: "sound.wpctl"
      width: parent.width
      visible: page.au.available !== undefined
      readonly property var def: (page.au.sinks || []).find(s => s.default) || null
      readonly property int others: (page.au.sinks || []).length - (sound.def ? 1 : 0)

      KVRow {
        k: "Default sink"
        v: page.au.available === false ? ("wpctl did not answer: " + (page.au.reason || "unknown")) : (sound.def ? sound.def.name : "none chosen - nothing has a default output")
        vColor: page.au.available === false ? Theme.error : (sound.def ? Theme.text : Theme.warn)
      }
      KVRow {
        visible: sound.def !== null
        k: "Volume"
        v: sound.def ? (Math.round(sound.def.volume * 100) + "%" + (sound.def.muted ? " (muted)" : "")) : ""
        vColor: sound.def && sound.def.muted ? Theme.subtext : Theme.text
      }
      KVRow {
        visible: sound.others > 0
        k: "Other sinks"
        v: sound.others + " more available"
      }
    }

    Card {
      id: mic
      title: "Input"
      dotState: DeviceStore.health("microphone")
      info: "mic.capture"
      width: parent.width
      visible: page.au.available !== undefined || page.mi.available !== undefined
      readonly property var def: (page.au.sources || []).find(s => s.default) || null
      readonly property var cap: (page.mi.capture || {}).mic || {}

      KVRow {
        k: "Default source"
        v: page.au.available === false ? ("wpctl did not answer: " + (page.au.reason || "unknown")) : (mic.def ? mic.def.name : "none chosen - nothing has a default input")
        vColor: page.au.available === false ? Theme.error : (mic.def ? Theme.text : Theme.warn)
      }
      KVRow {
        visible: mic.def !== null
        k: "Level"
        v: mic.def ? (Math.round(mic.def.volume * 100) + "%" + (mic.def.muted ? " (muted)" : "")) : ""
        vColor: mic.def && mic.def.muted ? Theme.subtext : Theme.text
      }
      KVRow {
        k: "Capturing now"
        v: mic.cap.active === undefined ? "not collected" : (mic.cap.active ? ((mic.cap.apps || []).join(", ") || "yes (app unnamed)") : "nothing listening")
        vColor: mic.cap.active ? Theme.warn : Theme.text
      }
    }

    // ---- BLUETOOTH -----------------------------------------------------------------

    SectionLabel {
      text: "BLUETOOTH"
    }

    Card {
      id: blue
      title: "Devices"
      dotState: DeviceStore.health("bluetooth")
      info: "bluetooth.power"
      width: parent.width
      visible: page.bt.available !== undefined
      readonly property var connected: (page.bt.devices || []).filter(d => d.connected)

      KVRow {
        k: "Radio"
        v: !page.bt.adapter ? "no adapter" : (page.bt.adapter.powered ? "on" : "off (a posture, not a fault)")
      }
      KVRow {
        visible: page.bt.adapter !== null && page.bt.adapter !== undefined
        k: "Connected"
        v: blue.connected.length > 0 ? blue.connected.map(d => d.name).join(", ") : "nothing connected"
        wrap: true
      }
      KVRow {
        visible: (page.bt.devices || []).length > 0
        k: "Paired"
        v: (page.bt.devices || []).filter(d => d.paired).length + " known to this machine"
      }
    }
  }
}
