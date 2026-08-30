// Color: the two layers that move what colour the glass shows, kept apart because they
// are not the same kind of thing. The warm layer is a preference and gets dials. The
// calibration is correctness and gets a switch with a warning on it. The panel's own
// brightness is the third layer and lives on its own page; the stack card at the top
// names all three so the seam between them is visible rather than implied.
//
// Every value here is read from `device-manager warmth` and `device-manager color`, and
// every button spawns the same CLI a terminal user would type. Measurement is
// deliberately absent: this is a control panel, not an instrument.
import QtQuick
import qs
import qs.devices

Flickable {
  id: page
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  contentHeight: col.implicitHeight + Theme.pad

  readonly property var c: DeviceStore.overview.color || {}
  readonly property var w: DeviceStore.overview.warmth || {}
  readonly property var mult: (page.w.multipliers) || {}
  readonly property var ref: (page.w.reference) || {}
  readonly property bool onGamma: page.w.requested === "gamma-hold"
  readonly property bool onNight: page.w.requested === "night-light"

  // Where the current multipliers sit along the measured curve: the level t that solves
  // green = greenRef^t, cross-checked against blue. Off the curve (hand-tuned tint)
  // there is no honest single number, so null - the channel dials own that state.
  readonly property var level: {
    if (!onGamma)
      return page.w.requested === "off" ? 0 : null;
    var gr = parseFloat(ref.green || "0"), br = parseFloat(ref.blue || "0");
    if (!(gr > 0 && gr < 1 && br > 0 && br < 1))
      return null;
    var tg = Math.log(Math.max(parseFloat(mult.green || "1"), 0.0001)) / Math.log(gr);
    var tb = Math.log(Math.max(parseFloat(mult.blue || "1"), 0.0001)) / Math.log(br);
    if (!isFinite(tg) || !isFinite(tb) || Math.abs(tg - tb) > 0.06)
      return null;
    return Math.round(tg * 100);
  }

  // Fine-tune disclosure: the channel dials and status rows are all still here, one
  // click down, so the card leads with the controls that get touched and not the
  // ones that got measured once.
  property bool fineTune: false

  function ovrFor(name) {
    var l = page.w.overrides || [];
    for (var i = 0; i < l.length; i++)
      if (l[i].name === name)
        return l[i];
    return null;
  }

  // Declared resting state (module outputDefaults) for one output: what the holder
  // applies when no runtime override names it. Same shape as an override.
  function defFor(name) {
    var l = page.w.defaults || [];
    for (var i = 0; i < l.length; i++)
      if (l[i].name === name)
        return l[i];
    return null;
  }

  // Level along the measured curve for a green/blue pair; -1 when the pair is off the
  // curve (hand-tuned tint) and no single number describes it honestly.
  function levelOfMult(g, b) {
    var gr = parseFloat(ref.green || "0"), br = parseFloat(ref.blue || "0");
    if (!(gr > 0 && gr < 1 && br > 0 && br < 1))
      return -1;
    var tg = Math.log(Math.max(g, 0.0001)) / Math.log(gr);
    var tb = Math.log(Math.max(b, 0.0001)) / Math.log(br);
    if (!isFinite(tg) || !isFinite(tb) || Math.abs(tg - tb) > 0.06)
      return -1;
    return Math.round(tg * 100);
  }

  // What the warm layer does to one named output, as a short label for the pipeline
  // diagram and the per-monitor rows.
  function warmLabelFor(name) {
    if (page.w.engine === "off")
      return "off";
    if (page.w.engine === "night-light")
      return (page.w.temp || "?") + " K in (all outputs)";
    var o = ovrFor(name);
    var tag = "";
    if (o === null) {
      o = defFor(name);
      tag = o === null ? "" : " (declared)";
    }
    if (o === null)
      return page.level === null ? "default (custom)" : "default " + (page.level === 0 ? "0%" : page.level + "%");
    var lv = levelOfMult(parseFloat(o.green), parseFloat(o.blue));
    return (lv === -1 ? o.red + "/" + o.green + "/" + o.blue : (lv === 0 ? "unwarmed (0%)" : lv + "%")) + tag;
  }

  // One box of the pipeline diagram.
  component PipeBox: Rectangle {
    property string label: ""
    property string sub: ""
    property bool active: true
    color: "transparent"
    border.color: active ? Theme.accent : Theme.outline
    border.width: 1
    radius: 4
    implicitWidth: pbCol.implicitWidth + 16
    implicitHeight: pbCol.implicitHeight + 10
    Column {
      id: pbCol
      anchors.centerIn: parent
      Text {
        text: parent.parent.label
        color: parent.parent.active ? Theme.text : Theme.subtext
        font.pointSize: Theme.fontS
        anchors.horizontalCenter: parent.horizontalCenter
      }
      Text {
        visible: text.length > 0
        text: parent.parent.sub
        color: Theme.subtext
        font.pointSize: Theme.fontS - 1
        anchors.horizontalCenter: parent.horizontalCenter
      }
    }
  }

  Column {
    id: col
    width: parent.width
    spacing: Theme.pad

    Text {
      text: "Color"
      color: Theme.text
      font.pointSize: Theme.fontXL
      font.bold: true
    }

    // The whole stack in four lines. Which layer is doing what, and where each one is
    // controlled - the question that used to need three shells to answer.
    Card {
      title: "What is touching the glass"
      info: "color.stack"
      width: parent.width

      // The pipeline, one row per visible output, built from what is actually plugged
      // in. Boxes light up when their layer is active on that output. The clamp box
      // appears on every output because the KMS patch programs every CRTC niri drives -
      // the matrix was measured on the primary, and that asymmetry is worth seeing.
      Column {
        width: parent.width
        spacing: Theme.padS
        topPadding: 2

        Repeater {
          model: DeviceStore.outputList().filter(function (o) { return o.role !== "parking"; })
          delegate: Flow {
            id: pipe
            required property var modelData
            readonly property bool clampOn: {
              var m = (DeviceStore.overview.color || {}).mode;
              return m === "clamp" || m === "absent"; // missing file = clamp, the patch's own rule
            }
            width: parent.width
            spacing: 6

            Text {
              text: pipe.modelData.name + (pipe.modelData.role !== "unknown" ? "  (" + pipe.modelData.role + ")" : "")
              color: Theme.text
              font.pointSize: Theme.fontS
              font.bold: true
              width: Theme.labelWidth
              anchors.verticalCenter: parent.verticalCenter
            }
            PipeBox {
              label: "app buffer"
              sub: "sRGB content"
              active: false
              anchors.verticalCenter: parent.verticalCenter
            }
            Text { text: "→"; color: Theme.subtext; anchors.verticalCenter: parent.verticalCenter }
            PipeBox {
              label: "sRGB clamp"
              sub: pipe.clampOn ? (pipe.modelData.role === "primary" ? "KMS matrix, measured here" : "the primary's matrix") : "off"
              active: pipe.clampOn
              anchors.verticalCenter: parent.verticalCenter
            }
            Text { text: "→"; color: Theme.subtext; anchors.verticalCenter: parent.verticalCenter }
            PipeBox {
              label: "warm layer"
              sub: page.warmLabelFor(pipe.modelData.name)
              active: page.w.engine !== "off"
              anchors.verticalCenter: parent.verticalCenter
            }
            Text { text: "→"; color: Theme.subtext; anchors.verticalCenter: parent.verticalCenter }
            PipeBox {
              label: "panel"
              sub: pipe.modelData.role === "primary" ? "brightness via DDC" : "its own controls"
              active: true
              anchors.verticalCenter: parent.verticalCenter
            }
            Text { text: "→  glass"; color: Theme.text; font.pointSize: Theme.fontS; anchors.verticalCenter: parent.verticalCenter }
          }
        }

        Text {
          width: parent.width
          text: "The parking output is omitted: it exists so hidden desktops have somewhere to live, and nothing it shows ever reaches an eye. Screenshots and streams tap the app buffer at the far left, which is why a capture never shows the clamp or the warmth."
          color: Theme.subtext
          font.pointSize: Theme.fontS
          wrapMode: Text.Wrap
        }
      }

      KVRow {
        k: "Panel"
        v: {
          var l = ((DeviceStore.overview.brightness || {}).list) || [];
          for (var i = 0; i < l.length; i++)
            if (l[i].supported)
              return "brightness " + l[i].brightness.value + ", contrast " + l[i].contrast.value + "  (Brightness page)";
          return "not read yet  (Brightness page)";
        }
      }
      KVRow {
        k: "Warm layer"
        v: {
          if (page.w.available === undefined)
            return "not collected yet";
          if (page.w.engine === "gamma-hold")
            return "gamma-hold  " + (page.mult.red || "?") + " / " + (page.mult.green || "?") + " / " + (page.mult.blue || "?");
          if (page.w.engine === "night-light")
            return "night light  " + (page.w.temp || "?") + "K in (wlsunset)";
          return "off - the calibrated base alone";
        }
        vColor: page.w.engine === "off" ? Theme.subtext : Theme.text
      }
      KVRow {
        k: "Calibration"
        v: page.c.effective === "clamp" ? "sRGB clamp on, measured gamut matrix" : (page.c.effective || "not collected yet")
        vColor: page.c.effective === "clamp" ? Theme.text : Theme.warn
      }
      Text {
        width: parent.width
        text: "Layers compose bottom to top: the panel sets how much light there is, the calibration makes the colour correct, the warm layer then moves the white where you want it. Only the top one is a preference - turning the calibration off does not give you a neutral screen, it gives you an uncorrected one."
        color: Theme.subtext
        font.pointSize: Theme.fontS
        wrapMode: Text.Wrap
      }
    }

    // ---- the warm layer ------------------------------------------------------------
    Card {
      title: "Screen warmth (gamma ramps)"
      dotState: DeviceStore.health("warmth")
      info: "color.warmth"
      width: parent.width

      // The dial that answers "warmer / less warm" at f.lux speed: one number along
      // the measured curve, hue held to the lived white's own path so no level can
      // introduce a cast. Deliberately above the engine cards - this is the control
      // that gets touched weekly; the engines are the control that gets touched once.
      Column {
        width: parent.width
        spacing: Theme.padS

        Row {
          spacing: Theme.pad

          Text {
            text: "Warmth"
            color: Theme.subtext
            font.pointSize: Theme.fontM
            width: Theme.labelWidth
            anchors.verticalCenter: parent.verticalCenter
          }
          InfoDot {
            topic: "color.warmthLevel"
            anchors.verticalCenter: parent.verticalCenter
          }
          Text {
            text: page.level === null
                    ? (page.onNight ? "set by the night-light engine below" : "custom (off the curve; channel dials own this)")
                    : page.level === 0 ? "off" : page.level + "%" + (page.level === 100 ? " = the lived white" : "")
            color: page.level === null && !page.onNight ? Theme.warn : Theme.text
            font.pointSize: Theme.fontM
            font.family: "monospace"
            anchors.verticalCenter: parent.verticalCenter
          }
          Row {
            spacing: 4
            anchors.verticalCenter: parent.verticalCenter
            Repeater {
              model: [-10, -5, 5, 10]
              delegate: AButton {
                required property var modelData
                readonly property int target: Math.max(0, Math.min(125, (page.level === null ? 100 : page.level) + modelData))
                label: (modelData > 0 ? "+" : "") + modelData
                enabled_: page.w.moduleEnabled === true && target !== page.level
                disabledReason: page.w.moduleEnabled !== true ? "The warm-layer module is not in the running system; enabling it is a rebuild, not a runtime switch." : "Already at that level."
                onClicked: DeviceStore.warmthLevel(target)
              }
            }
          }
        }

        Row {
          spacing: 4
          leftPadding: Theme.labelWidth + Theme.pad

          Repeater {
            model: [0, 60, 80, 100, 110]
            delegate: AButton {
              required property var modelData
              label: modelData === 0 ? "off" : modelData === 100 ? "100% (lived)" : modelData + "%"
              accent: modelData === 100 && page.level === 100
              enabled_: page.w.moduleEnabled === true && page.level !== modelData
              disabledReason: page.w.moduleEnabled !== true ? "The warm-layer module is not in the running system; enabling it is a rebuild, not a runtime switch." : "Already at that level."
              onClicked: DeviceStore.warmthLevel(modelData)
            }
          }
        }
      }

      // Per-monitor: the dial above warms every output; a row here pins one monitor to
      // its own level (a TV that should stay neutral) while the rest follow. Built from
      // whatever is plugged in; parking is skipped because nothing it shows is seen.
      Column {
        visible: page.onGamma
        width: parent.width
        spacing: 4
        topPadding: Theme.padS

        Repeater {
          model: DeviceStore.outputList().filter(function (o) { return o.role !== "parking"; })
          delegate: Row {
            id: mon
            required property var modelData
            readonly property var ovr: page.ovrFor(modelData.name)
            readonly property var dflt: page.defFor(modelData.name)
            // What the holder actually applies here: runtime override first, declared
            // resting state second, null when the output follows the global dial.
            readonly property var eff: ovr !== null ? ovr : dflt
            readonly property int monLevel: eff === null ? -2 : page.levelOfMult(parseFloat(eff.green), parseFloat(eff.blue))
            spacing: Theme.pad
            width: parent.width

            Text {
              text: mon.modelData.name
              color: Theme.subtext
              font.pointSize: Theme.fontM
              width: Theme.labelWidth
              anchors.verticalCenter: parent.verticalCenter
            }
            Text {
              text: mon.eff === null ? "follows the dial"
                    : (mon.monLevel === -1 ? (mon.eff.red + "/" + mon.eff.green + "/" + mon.eff.blue + " (custom)")
                       : mon.monLevel === 0 ? "unwarmed (0%)" : mon.monLevel + "%")
                      + (mon.ovr === null ? " (declared)" : "")
              color: mon.eff === null ? Theme.subtext : Theme.text
              font.pointSize: Theme.fontM
              font.family: "monospace"
              anchors.verticalCenter: parent.verticalCenter
            }
            Row {
              spacing: 4
              anchors.verticalCenter: parent.verticalCenter
              Repeater {
                model: [-10, 10]
                delegate: AButton {
                  required property var modelData
                  readonly property int base: mon.eff === null
                    ? (page.level === null || page.level < 0 ? 100 : page.level)
                    : (mon.monLevel < 0 ? 100 : mon.monLevel)
                  readonly property int target: Math.max(0, Math.min(125, base + modelData))
                  label: (modelData > 0 ? "+" : "") + modelData
                  enabled_: page.w.moduleEnabled === true
                  disabledReason: "The warm-layer module is not in the running system; enabling it is a rebuild, not a runtime switch."
                  onClicked: DeviceStore.warmthLevelFor(mon.modelData.name, target)
                }
              }
              AButton {
                label: "0%"
                enabled_: page.w.moduleEnabled === true && mon.monLevel !== 0
                disabledReason: page.w.moduleEnabled !== true ? "The warm-layer module is not in the running system." : "Already unwarmed."
                onClicked: DeviceStore.warmthLevelFor(mon.modelData.name, 0)
              }
              AButton {
                visible: mon.ovr !== null
                // With a declared resting state, clearing the override lands there,
                // not on the dial - say where the button actually goes.
                label: mon.dflt === null ? "follow the dial" : "declared default"
                enabled_: page.w.moduleEnabled === true
                disabledReason: "The warm-layer module is not in the running system."
                onClicked: DeviceStore.warmthResetFor(mon.modelData.name)
              }
            }
          }
        }
      }

      KVRow {
        visible: page.fineTune
        k: "Engine"
        v: {
          if (page.w.available === undefined)
            return "not collected yet";
          if (page.w.requested !== page.w.engine)
            return page.w.engine + " is holding the ramps, but " + page.w.requested + " was asked for";
          return page.w.engine === "gamma-hold" ? "gamma-hold (per-channel, two axes)" : page.w.engine === "night-light" ? "night light (wlsunset, one axis)" : "off";
        }
        vColor: page.w.requested !== page.w.engine ? Theme.warn : Theme.text
        info: "color.engines"
      }
      KVRow {
        visible: page.fineTune
        k: "Survives login"
        v: {
          if (page.w.unmanaged)
            return "no - a gamma-hold nobody manages is holding the ramps; it dies at logout";
          if (page.w.stateFile === "absent")
            return "yes - no state file, so the measured default is restored";
          return "yes - " + page.w.stateFile;
        }
        vColor: page.w.unmanaged ? Theme.warn : Theme.text
        mono: !page.w.unmanaged && page.w.stateFile !== "absent"
      }
      Text {
        visible: page.w.unmanaged === true
        width: parent.width
        text: "Click gamma-hold above to hand the ramps to the managed service. Nothing on screen will change; the difference is that the white then comes back after a logout instead of reverting to whatever the login units decide."
        color: Theme.warn
        font.pointSize: Theme.fontS
        wrapMode: Text.Wrap
      }

      Row {
        spacing: Theme.padS
        topPadding: Theme.padS

        AButton {
          label: "gamma-hold"
          accent: page.w.requested === "gamma-hold"
          // Still clickable while an unmanaged gamma-hold owns the ramps: that is
          // exactly the state this button fixes, by handing them to the service.
          enabled_: (page.w.requested !== "gamma-hold" || page.w.unmanaged === true) && page.w.moduleEnabled === true
          disabledReason: page.w.moduleEnabled !== true ? "The warm-layer module is not in the running system; enabling it is a rebuild, not a runtime switch." : "gamma-hold is already the engine."
          onClicked: Modals.confirm({
            title: "Hold the warm white with gamma-hold",
            body: "Switches off the night light, waits for wlsunset to let go of the ramps, and starts gamma-hold at the multipliers below. Only one client can hold an output's gamma, which is why this is a swap and not an addition.",
            actionLabel: "Switch",
            run: function () {
              DeviceStore.warmthEngine("gamma-hold");
            }
          })
        }
        AButton {
          label: "Night light"
          accent: page.w.requested === "night-light"
          enabled_: page.w.requested !== "night-light"
          disabledReason: "The night light is already the engine."
          onClicked: Modals.confirm({
            title: "Hand the ramps to the night light",
            body: "Stops gamma-hold and enables Noctalia's night light, which runs wlsunset at the temperature below. One axis only: the closest it got to the measured white still reads slightly green beside it. Kept because temperature is what most software means by warmth.",
            actionLabel: "Switch",
            run: function () {
              DeviceStore.warmthEngine("night-light");
            }
          })
        }
        AButton {
          label: "Off"
          danger: true
          enabled_: page.w.requested !== "off"
          disabledReason: "The warm layer is already off."
          onClicked: Modals.confirm({
            title: "Turn the warm layer off",
            body: "Stops both engines and leaves the calibrated base alone - the state to inspect a photo in. The calibration stays on, so colour stays correct; only the evening warmth goes. This survives a relogin, so remember to come back.",
            actionLabel: "Turn off",
            danger: true,
            run: function () {
              DeviceStore.warmthEngine("off");
            }
          })
        }
      }

      // The disclosure: everything below got measured once and gets read rarely.
      Row {
        spacing: Theme.padS
        topPadding: Theme.padS

        AButton {
          label: page.fineTune ? "Fine-tune ▾" : "Fine-tune ▸"
          onClicked: page.fineTune = !page.fineTune
        }
        Text {
          visible: !page.fineTune
          text: "engine status, per-channel dials, the measured set"
          color: Theme.subtext
          font.pointSize: Theme.fontS
          anchors.verticalCenter: parent.verticalCenter
        }
      }

      // Per-channel dials. Visible for the gamma-hold engine only, because a
      // multiplier means nothing to wlsunset.
      Column {
        visible: page.onGamma && page.fineTune
        width: parent.width
        spacing: Theme.padS
        topPadding: Theme.padS

        Repeater {
          model: [
            { key: "red", label: "Red" },
            { key: "green", label: "Green" },
            { key: "blue", label: "Blue" }
          ]
          delegate: Row {
            id: chan
            required property var modelData
            readonly property real val: parseFloat(page.mult[modelData.key] || "1")
            readonly property real refVal: parseFloat(page.ref[modelData.key] || "1")
            spacing: Theme.pad
            width: parent.width

            Text {
              text: chan.modelData.label
              color: Theme.subtext
              font.pointSize: Theme.fontM
              width: Theme.labelWidth
              anchors.verticalCenter: parent.verticalCenter
            }

            // The meter, with a tick where the measured value sits, so a hand-tuned
            // white always shows how far it has drifted from the one that was verified.
            Rectangle {
              width: 220
              height: 10
              radius: 5
              color: Theme.bgDeep
              border.color: Theme.outline
              border.width: 1
              anchors.verticalCenter: parent.verticalCenter
              Rectangle {
                width: Math.max(4, parent.width * Math.min(1, chan.val))
                height: parent.height
                radius: 5
                color: Theme.accent
              }
              Rectangle {
                width: 2
                height: parent.height + 6
                y: -3
                x: parent.width * Math.min(1, chan.refVal) - 1
                color: Theme.text
                opacity: 0.55
              }
            }

            Text {
              text: chan.val.toFixed(4)
              color: Math.abs(chan.val - chan.refVal) < 0.00005 ? Theme.text : Theme.warn
              font.pointSize: Theme.fontM
              font.family: "monospace"
              anchors.verticalCenter: parent.verticalCenter
            }

            Row {
              spacing: 4
              anchors.verticalCenter: parent.verticalCenter
              Repeater {
                model: [-0.01, -0.001, 0.001, 0.01]
                delegate: AButton {
                  required property var modelData
                  label: (modelData > 0 ? "+" : "") + modelData.toFixed(3)
                  enabled_: chan.val + modelData >= 0.05 && chan.val + modelData <= 1.0
                  disabledReason: "Multipliers are bounded to 0.05 through 1.0. Above one the ramp clips; below 0.05 the screen is effectively black, and this value survives a relogin."
                  onClicked: DeviceStore.warmthNudge(chan.modelData.key, modelData)
                }
              }
            }
          }
        }

        Row {
          spacing: Theme.padS
          topPadding: Theme.padS

          AButton {
            label: "Lived white (measured)"
            accent: true
            enabled_: page.w.atReference !== true
            disabledReason: "Already at the measured multipliers."
            onClicked: DeviceStore.warmthReset()
          }
          Text {
            text: (page.ref.red || "?") + " / " + (page.ref.green || "?") + " / " + (page.ref.blue || "?")
            color: Theme.subtext
            font.pointSize: Theme.fontM
            font.family: "monospace"
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        Text {
          width: parent.width
          text: "These three were solved against a colorimeter on 2026-08-20 and match the MacBook's lived white - True Tone plus f.lux - to within instrument noise on both axes. The meter has been returned, so a value moved off them cannot be verified again on this hardware; the measured set is one click away for that reason."
          color: Theme.subtext
          font.pointSize: Theme.fontS
          wrapMode: Text.Wrap
        }
      }

      // The night light's one dial.
      Column {
        visible: page.onNight
        width: parent.width
        spacing: Theme.padS
        topPadding: Theme.padS

        Row {
          spacing: Theme.pad
          width: parent.width

          Text {
            text: "Temperature"
            color: Theme.subtext
            font.pointSize: Theme.fontM
            width: Theme.labelWidth
            anchors.verticalCenter: parent.verticalCenter
          }
          Text {
            text: (page.w.temp || "?") + " K in"
            color: Theme.text
            font.pointSize: Theme.fontM
            font.family: "monospace"
            anchors.verticalCenter: parent.verticalCenter
          }
          Row {
            spacing: 4
            anchors.verticalCenter: parent.verticalCenter
            Repeater {
              model: [-200, -50, 50, 200]
              delegate: AButton {
                required property var modelData
                readonly property int cur: parseInt(page.w.temp || "3144")
                label: (modelData > 0 ? "+" : "") + modelData
                enabled_: cur + modelData >= 1000 && cur + modelData <= 10000
                disabledReason: "wlsunset is useful between 1000 and 10000 K."
                onClicked: DeviceStore.warmthTemp(cur + modelData)
              }
            }
          }
        }

        Text {
          width: parent.width
          text: "Kelvin here is what wlsunset is told, not what the panel emits: 3144 in measured about 2760 K out on this calibrated base. The whole dial is nominal, on every machine - f.lux set to 3100 measured 2762 K on the MacBook. Treat the number as a position, not a temperature."
          color: Theme.subtext
          font.pointSize: Theme.fontS
          wrapMode: Text.Wrap
        }
      }

      Text {
        visible: page.w.requested === "off"
        width: parent.width
        text: "No warm layer. The calibrated base alone - the state to judge a photo in, and the state a screenshot has always been in, since a gamma ramp never reaches the framebuffer."
        color: Theme.subtext
        font.pointSize: Theme.fontS
        wrapMode: Text.Wrap
      }
    }

    // ---- the calibration -----------------------------------------------------------
    Card {
      title: "sRGB clamp (niri patch)"
      dotState: DeviceStore.health("clamp")
      info: "color.clamp"
      width: parent.width

      KVRow {
        k: "Module"
        v: page.c.available === undefined ? "not collected yet" : (page.c.moduleEnabled ? "built into the running niri" : "not enabled in this generation")
        vColor: page.c.moduleEnabled ? Theme.text : Theme.warn
      }
      KVRow {
        k: "Mode file"
        v: page.c.modeFile === "absent" ? "absent (full clamp by default)" : (page.c.modeFile || "?")
        mono: true
        info: "color.mode"
      }
      KVRow {
        k: "Effective"
        v: page.c.effective || "?"
        // Green only for the daily posture. off/module-off warn, and a probe mode
        // (ctm-swap and friends) is a diagnostic being left on, not a healthy state.
        vColor: page.c.effective === "clamp" ? Theme.good : Theme.warn
      }

      Row {
        spacing: Theme.padS
        topPadding: Theme.padS

        AButton {
          label: "Clamp on"
          accent: true
          enabled_: page.c.effective !== "clamp" && page.c.moduleEnabled === true
          disabledReason: page.c.moduleEnabled !== true ? "The clamp module is not in the running system; enabling is a rebuild, not a runtime switch." : "The clamp is already on."
          onClicked: Modals.confirm({
            title: "Switch the clamp on",
            body: "Writes clamp to the mode file and re-arms scanout. Each physical output blinks once - that is the modeset landing.",
            actionLabel: "Switch",
            run: function () {
              DeviceStore.colorMode("clamp");
            }
          })
        }
        AButton {
          label: "Clamp off"
          danger: true
          enabled_: page.c.effective === "clamp"
          disabledReason: "The clamp is not currently on."
          onClicked: Modals.confirm({
            title: "Switch the clamp off",
            body: "This is not the way to a neutral screen - that is the warm layer's Off button above. Switching the clamp off removes the measured gamut correction, so wide-gamut scanout returns and untagged sRGB content oversaturates on the LG. Useful only for judging wide-gamut content in software that manages colour itself. Same one-blink apply.",
            actionLabel: "Switch off",
            danger: true,
            run: function () {
              DeviceStore.colorMode("off");
            }
          })
        }
      }
    }

    Card {
      title: "Scanout revive (niri-srgb-scanout-revive)"
      info: "color.mode"
      width: parent.width

      KVRow {
        k: "State"
        v: (page.c.revive || {}).ActiveState ? ((page.c.revive.ActiveState) + " / " + (page.c.revive.SubState || "?")) : "not collected"
      }
      KVRow {
        k: "Result"
        v: (page.c.revive || {}).Result || "?"
        vColor: (page.c.revive || {}).Result === "success" ? Theme.good : Theme.warn
      }
      KVRow {
        k: "Last run"
        v: (page.c.revive || {}).ExecMainExitTimestamp || "never"
      }
      Text {
        width: parent.width
        text: "Some boots come up with the color pipeline stored but inert at scanout, undetectably. This oneshot off-and-on cycles each output at login so no boot can stay dead; the mode switch above reuses it as the apply lever."
        color: Theme.subtext
        font.pointSize: Theme.fontS
        wrapMode: Text.Wrap
      }
    }

    Card {
      title: "Measurement lives elsewhere"
      width: parent.width
      Text {
        width: parent.width
        text: "The gamut matrix was measured against the MacBook reference at delta E00 1.26, and the warm layer's multipliers against its lived white a month later (subsystems/color-management). The meter, the patches and the calibration pipeline stay there: a stream or a screenshot is never a measurement, and neither is this app."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
      }
    }
  }
}
