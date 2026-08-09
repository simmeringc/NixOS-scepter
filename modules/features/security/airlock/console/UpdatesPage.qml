// Updates: the original Airlock pipeline, full width. Candidates with clocks and
// verdicts, the three lifecycle actions, the quarantine policy, and the separate
// firmware door. Apply-target logic mirrors the bar widget: newest READY candidate
// first, expedite path only when the agent flagged one.
import QtQuick
import qs

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true

  readonly property var pipeline: (Store.overview || {}).pipeline || {}
  readonly property var candidates: pipeline.candidates || []
  readonly property bool anyReady: candidates.some(c => c.state === "ready")

  function clockText(c) {
    if (c.state === "attention")
      return "build failed";
    if (c.remaining <= 0)
      return "ready";
    return Math.ceil(c.remaining / 86400) + "d left";
  }

  function applyTarget() {
    for (var i = candidates.length - 1; i >= 0; i--)
      if (candidates[i].state === "ready")
        return { date: candidates[i].date, expedite: false };
    if (pipeline.state === "expedite" && candidates.length > 0)
      return { date: candidates[candidates.length - 1].date, expedite: true };
    return null;
  }

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Update pipeline"
      dotState: Store.health("updates")

      KVRow {
        k: "State"
        v: pipeline.state || "…"
        vColor: pipeline.state === "attention" ? Theme.error : Theme.text
      }

      Text {
        visible: flick.candidates.length === 0
        text: "no candidates waiting — the weekly timer pulls the next one, or run it now"
        color: Theme.subtext
        font.pointSize: Theme.fontM
      }

      Repeater {
        model: flick.candidates
        delegate: Row {
          required property var modelData
          spacing: Theme.pad
          Text {
            text: modelData.date
            color: Theme.text
            font.pointSize: Theme.fontM
            font.family: "monospace"
          }
          Text {
            text: flick.clockText(modelData)
            color: modelData.state === "ready" ? Theme.good : modelData.state === "attention" ? Theme.error : Theme.text
            font.pointSize: Theme.fontM
          }
          Text {
            text: "build " + modelData.build
            color: modelData.build === "ok" ? Theme.subtext : Theme.error
            font.pointSize: Theme.fontM
          }
          Text {
            text: modelData.cves_new + " new CVE"
            color: modelData.cves_new > 0 ? Theme.warn : Theme.subtext
            font.pointSize: Theme.fontM
          }
          Text {
            text: "agent: " + modelData.agent
            color: modelData.agent === "routine" ? Theme.subtext : Theme.warn
            font.pointSize: Theme.fontM
          }
        }
      }

      Row {
        spacing: Theme.padS
        AButton {
          label: "Run updates now"
          onClicked: {
            Store.runPull();
            Store.refresh();
          }
        }
        AButton {
          label: "Open report"
          enabled_: flick.candidates.length > 0
          onClicked: Store.term("airlock report | ${PAGER:-less}")
        }
        AButton {
          label: flick.anyReady ? "Apply ready candidate" : (flick.pipeline.state === "expedite" ? "Apply (expedite)" : "Apply")
          accent: true
          enabled_: flick.applyTarget() !== null
          onClicked: {
            var t = flick.applyTarget();
            if (t !== null)
              Store.term("airlock apply " + t.date + (t.expedite ? " --expedite" : ""));
          }
        }
        AButton {
          label: "Rollback"
          onClicked: Store.term("airlock rollback")
        }
      }
    }

    Card {
      width: parent.width
      title: "Quarantine policy"

      KVRow {
        k: "Trusted inputs"
        v: "nixpkgs, home-manager, flake-parts, import-tree, plasma-manager, sops-nix"
      }
      Text {
        text: "Trusted inputs age this many days before apply opens (unknown inputs: 30). Changing it edits the declared config and switches, in a terminal, with the diff on screen."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
        width: parent.width
      }
      Row {
        spacing: Theme.padS
        Repeater {
          model: [3, 7, 14, 30]
          delegate: AButton {
            required property var modelData
            label: modelData + "d"
            onClicked: Store.term("airlock config set quarantine.trustedDays " + modelData)
          }
        }
      }
    }

    Card {
      width: parent.width
      title: "Firmware (separate door)"

      KVRow {
        k: "Pending updates"
        v: String(((Store.overview || {}).firmware || {}).pending || 0)
      }
      Text {
        text: "Firmware never rides `apply`: a generation rollback cannot roll back a BIOS."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
        width: parent.width
      }
      AButton {
        label: "Apply firmware (fwupdmgr)"
        enabled_: (((Store.overview || {}).firmware || {}).pending || 0) > 0
        onClicked: Store.term("airlock firmware-apply")
      }
    }
  }
}
