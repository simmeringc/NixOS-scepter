// Color: the srgb-clamp posture. Reads the runtime mode file and the revive unit;
// switching modes goes through the CLI, which also re-arms scanout (the blink is the
// modeset landing - Docs: color.mode). Measurement is deliberately absent: this is a
// control panel, not an instrument (the design doc's boundary).
import QtQuick
import qs

Flickable {
  id: page
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  contentHeight: col.implicitHeight + Theme.pad

  readonly property var c: Store.overview.color || {}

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

    Card {
      title: "sRGB clamp (niri patch)"
      dotState: Store.health("color")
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
              Store.colorMode("clamp");
            }
          })
        }
        AButton {
          label: "Clamp off"
          enabled_: page.c.effective === "clamp"
          disabledReason: "The clamp is not currently on."
          onClicked: Modals.confirm({
            title: "Switch the clamp off",
            body: "Wide-gamut scanout returns: untagged sRGB content will oversaturate on the LG. Same one-blink apply.",
            actionLabel: "Switch off",
            danger: true,
            run: function () {
              Store.colorMode("off");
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
        text: "The gamut matrix was measured against the MacBook reference at delta E00 1.26 (subsystems/color-management). The meter, the patches and the calibration pipeline stay there: a stream or a screenshot is never a measurement, and neither is this app."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
      }
    }
  }
}
