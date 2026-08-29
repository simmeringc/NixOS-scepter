// Updates: the original Security Manager pipeline, and the page you administrate Nix
// from. Candidates with their clocks and verdicts, the report in a reader rather than
// a pager, the quarantine policy, the firmware door, and the generations you can fall
// back to. Every action that changes the machine goes through a confirmation that
// says what will happen first; the CLI it launches then asks again in its own
// terminal, because that is where the real gates live. Report call sites pass the
// store's term() as the openTerm callback, which the root report modal renders as its
// "Open in terminal" button.
import QtQuick
import qs
import qs.security

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  readonly property var pipeline: (SecurityStore.overview || {}).pipeline || {}
  readonly property var candidates: pipeline.candidates || []
  readonly property bool anyReady: candidates.some(c => c.state === "ready")

  function clockText(c) {
    if (c.state === "attention")
      return "build failed";
    if (c.remaining <= 0)
      return "ready to apply";
    var d = Math.ceil(c.remaining / 86400);
    return d + (d === 1 ? " day left" : " days left");
  }

  // Opens the report modal for one candidate date, with the terminal fallback the
  // modal offers when the in-window reader is not enough.
  function openReport(date) {
    Modals.report(date, function () {
      SecurityStore.term(date !== "" ? "security-manager report " + date + " | ${PAGER:-less}" : "security-manager report | ${PAGER:-less}");
    });
  }

  function applyTarget() {
    for (var i = candidates.length - 1; i >= 0; i--)
      if (candidates[i].state === "ready")
        return {
          date: candidates[i].date,
          expedite: false
        };
    if (pipeline.state === "expedite" && candidates.length > 0)
      return {
        date: candidates[candidates.length - 1].date,
        expedite: true
      };
    return null;
  }

  function doApply() {
    var t = applyTarget();
    if (t === null)
      return;
    Modals.confirm({
      title: t.expedite ? "Apply now, skipping quarantine" : "Apply this candidate",
      body: t.expedite ? "This jumps the quarantine queue. A terminal will open, show you the whole report, and require you to type the word expedite before anything changes. The vulnerability rescan still runs." : "A terminal will open. It rescans the candidate against fresh vulnerability feeds, shows anything that appeared since the pull, merges the branch into main, and switches the system. The previous generation stays in the boot menu.",
      detail: "security-manager apply " + t.date + (t.expedite ? " --expedite" : ""),
      actionLabel: t.expedite ? "Open expedite path" : "Open apply",
      danger: t.expedite,
      run: () => SecurityStore.term("security-manager apply " + t.date + (t.expedite ? " --expedite" : ""))
    });
  }

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    // ---- pipeline -----------------------------------------------------------------
    Card {
      width: parent.width
      title: "Update pipeline (nix flake)"
      dotState: SecurityStore.health("updates")
      info: "updates.pipeline"

      KVRow {
        k: "State"
        v: flick.pipeline.state || "loading"
        info: "updates.state"
        vColor: flick.pipeline.state === "attention" ? Theme.error : Theme.text
      }

      Text {
        visible: flick.candidates.length === 0
        text: "No candidate waiting. The weekly timer pulls the next one, or start it now."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
        width: parent.width
      }

      // One block per candidate, rather than a run-on line of bare values.
      Repeater {
        model: flick.candidates
        delegate: Rectangle {
          required property var modelData
          width: parent.width
          height: cand.implicitHeight + Theme.padS * 2
          radius: Theme.radius - 3
          color: Theme.bgDeep
          border.width: 1
          border.color: modelData.state === "attention" ? Theme.error : modelData.state === "ready" ? Theme.good : Theme.outline

          Column {
            id: cand
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: Theme.padS
            spacing: 5

            Row {
              spacing: Theme.padS
              Text {
                text: modelData.date
                color: Theme.text
                font.pointSize: Theme.fontM
                font.bold: true
                font.family: "monospace"
                anchors.verticalCenter: parent.verticalCenter
              }
              InfoDot {
                topic: "updates.candidate"
                size: 13
                anchors.verticalCenter: parent.verticalCenter
              }
              Text {
                text: flick.clockText(modelData)
                color: modelData.state === "ready" ? Theme.good : modelData.state === "attention" ? Theme.error : Theme.warn
                font.pointSize: Theme.fontM
                anchors.verticalCenter: parent.verticalCenter
              }
              InfoDot {
                topic: "updates.clock"
                size: 13
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Row {
              spacing: Theme.pad
              Row {
                spacing: 5
                Text {
                  text: "build " + modelData.build
                  color: modelData.build === "ok" ? Theme.subtext : Theme.error
                  font.pointSize: Theme.fontM
                  anchors.verticalCenter: parent.verticalCenter
                }
                InfoDot {
                  topic: "updates.build"
                  size: 13
                  anchors.verticalCenter: parent.verticalCenter
                }
              }
              Row {
                spacing: 5
                Text {
                  text: modelData.cves_new + " new advisories"
                  color: modelData.cves_new > 0 ? Theme.warn : Theme.subtext
                  font.pointSize: Theme.fontM
                  anchors.verticalCenter: parent.verticalCenter
                }
                InfoDot {
                  topic: "updates.cve"
                  size: 13
                  anchors.verticalCenter: parent.verticalCenter
                }
              }
              Row {
                spacing: 5
                Text {
                  text: "agent says " + modelData.agent
                  color: modelData.agent === "routine" ? Theme.subtext : Theme.warn
                  font.pointSize: Theme.fontM
                  anchors.verticalCenter: parent.verticalCenter
                }
                InfoDot {
                  topic: "updates.agent"
                  size: 13
                  anchors.verticalCenter: parent.verticalCenter
                }
              }
              AButton {
                label: "Read report"
                onClicked: flick.openReport(modelData.date)
                anchors.verticalCenter: parent.verticalCenter
              }
            }
          }
        }
      }

      Row {
        spacing: Theme.padS
        AButton {
          label: "Run updates now"
          onClicked: Modals.confirm({
            title: "Pull a new candidate",
            body: "Creates a branch with updated inputs, builds the whole system from it, scans it, and has the agent read it. It runs in the background at low priority and notifies you when it lands.\n\nNothing about the running system changes.",
            detail: "systemctl --user start security-manager-pull.service",
            actionLabel: "Start pull",
            run: () => SecurityStore.runPull()
          })
        }
        AButton {
          label: "Read latest report"
          enabled_: flick.candidates.length > 0
          disabledReason: "There is no candidate to report on yet. Pull one first."
          onClicked: flick.openReport("")
        }
        AButton {
          label: flick.pipeline.state === "expedite" && !flick.anyReady ? "Apply, expedited" : "Apply"
          accent: true
          enabled_: flick.applyTarget() !== null
          disabledReason: flick.candidates.length === 0 ? "There is no candidate to apply." : "The quarantine clock has not run out. Waiting is the defense: nearly every real supply-chain attack is found and pulled within days of publication. If this candidate carries an urgent fix, the agent flags it and an expedite path opens."
          onClicked: flick.doApply()
        }
      }
    }

    // ---- quarantine ---------------------------------------------------------------
    Card {
      width: parent.width
      title: "Quarantine policy"
      info: "updates.quarantine"

      KVRow {
        k: "Trusted inputs"
        v: "nixpkgs, home-manager, flake-parts, import-tree, sops-nix"
        info: "updates.inputs"
        wrap: true
      }
      KVRow {
        k: "Trusted wait"
        v: "7 days"
      }
      KVRow {
        k: "Unknown inputs"
        v: "30 days"
      }
      Text {
        text: "Changing the trusted wait edits one line in your host configuration, shows the diff, switches, and commits it."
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
            label: modelData + " days"
            onClicked: Modals.confirm({
              title: "Set the trusted wait to " + modelData + " days",
              body: "This is a real configuration change, not an app setting. A terminal opens, shows you the one-line diff against your host configuration, asks to confirm, rebuilds the system, then commits and pushes.\n\nShorter means fresher software and less time for the world to catch a bad release. Longer means the opposite.",
              detail: "security-manager config set quarantine.trustedDays " + modelData,
              actionLabel: "Open the change",
              run: () => SecurityStore.term("security-manager config set quarantine.trustedDays " + modelData)
            })
          }
        }
      }
    }

    // ---- firmware -----------------------------------------------------------------
    Card {
      width: parent.width
      title: "Firmware (fwupd)"
      info: "updates.firmware"

      KVRow {
        k: "Pending updates"
        v: String(((SecurityStore.overview || {}).firmware || {}).pending || 0)
      }
      KVRow {
        k: "Update service"
        v: ((SecurityStore.overview || {}).firmware || {}).daemon || "unknown"
      }
      Text {
        text: "Firmware never rides the apply button. A generation rollback cannot roll back a BIOS."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
        width: parent.width
      }
      AButton {
        label: "Apply firmware (fwupdmgr)"
        danger: true
        enabled_: (((SecurityStore.overview || {}).firmware || {}).pending || 0) > 0
        disabledReason: "No firmware updates are pending. This machine checks daily."
        onClicked: Modals.confirm({
          title: "Apply firmware updates",
          body: "This is the one action on this page with no undo. Rolling back a system generation cannot roll back firmware.\n\nA terminal opens and hands you to the vendor tool, which shows the release notes and asks per device. Do not interrupt it once a device starts flashing.",
          detail: "security-manager firmware-apply",
          actionLabel: "Open firmware update",
          danger: true,
          run: () => SecurityStore.term("security-manager firmware-apply")
        })
      }
    }

    // ---- generations --------------------------------------------------------------
    Card {
      width: parent.width
      title: "System generations (nix profiles)"
      info: "updates.generations"
      constrain: false

      Text {
        visible: (SecurityStore.generations || []).length === 0
        text: "No generations listed."
        color: Theme.subtext
        font.pointSize: Theme.fontM
      }

      Repeater {
        model: (SecurityStore.generations || []).slice(0, 8)
        delegate: Row {
          required property var modelData
          spacing: Theme.pad
          width: parent.width

          Text {
            text: modelData.current ? "current" : ""
            color: Theme.good
            font.pointSize: Theme.fontS
            width: 54
            anchors.verticalCenter: parent.verticalCenter
          }
          Text {
            text: String(modelData.number)
            color: Theme.text
            font.family: "monospace"
            font.pointSize: Theme.fontM
            width: 46
            anchors.verticalCenter: parent.verticalCenter
          }
          Text {
            text: SecurityStore.fmtTs(modelData.built)
            color: Theme.subtext
            font.pointSize: Theme.fontM
            width: 110
            anchors.verticalCenter: parent.verticalCenter
          }
          AButton {
            visible: !modelData.current
            label: "Roll back to this"
            anchors.verticalCenter: parent.verticalCenter
            onClicked: Modals.confirm({
              title: "Roll back to generation " + modelData.number,
              body: "Switches the running system to that generation. It is atomic and takes seconds, and the current generation stays in the boot menu so you can come forward again.\n\nThis does not change your repository. The next apply will move you forward unless you also fix what caused the problem.",
              detail: "sudo nix-env --switch-generation " + modelData.number + " -p /nix/var/nix/profiles/system && sudo /nix/var/nix/profiles/system/bin/switch-to-configuration switch",
              actionLabel: "Open rollback",
              danger: true,
              run: () => SecurityStore.term("sudo nix-env --switch-generation " + modelData.number + " -p /nix/var/nix/profiles/system && sudo /nix/var/nix/profiles/system/bin/switch-to-configuration switch")
            })
          }
        }
      }

      AButton {
        label: "Roll back one generation"
        onClicked: Modals.confirm({
          title: "Roll back to the previous generation",
          body: "Switches the system back one step and asks for confirmation in the terminal first. This is the fastest recovery available on this machine, faster than any backup restore.",
          detail: "security-manager rollback",
          actionLabel: "Open rollback",
          run: () => SecurityStore.term("security-manager rollback")
        })
      }
    }
  }
}
