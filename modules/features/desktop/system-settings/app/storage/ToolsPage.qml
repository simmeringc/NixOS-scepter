// Tools: the programs underneath every other storage page, and the way to reach them
// directly.
//
// This is the same move the security section makes for the security tooling - the window
// is a way INTO the system rather than a wall in front of it. Every number on the other
// pages came from one of these, and naming them is what lets someone on a machine with no
// desktop know what to reach for.
//
// A tool this machine does not have is shown as absent rather than offered as a button that
// fails when pressed. The CLI answers which are present, so this page cannot claim one that
// is not installed.
import QtQuick
import Quickshell
import qs
import qs.storage

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  function group(kind) {
    return (StorageStore.tools || []).filter(t => t.kind === kind);
  }

  readonly property var sections: [
    {
      key: "gui",
      title: "Graphical",
      blurb: "Open in their own window."
    },
    {
      key: "term",
      title: "Terminal",
      blurb: "Open in a terminal. These are the ones that also work over ssh, which is when you tend to need them most."
    },
    {
      key: "root",
      title: "Privileged",
      blurb: "These need root, so the button opens the manual rather than the tool: running one usefully takes a device argument and a decision. Every number this app shows about drive health, encryption and backups came from one of them, collected once every fifteen minutes so the window itself never needs privilege."
    }
  ]

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "What is doing the work"
      info: "tools.surface"

      Text {
        width: parent.width
        text: "Nothing in this window does anything you could not do from a terminal. This page says what, so the app is a door rather than a wall."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }
    }

    Repeater {
      model: flick.sections

      delegate: Card {
        id: section
        required property var modelData
        readonly property var items: flick.group(modelData.key)

        width: col.width
        visible: items.length > 0
        title: modelData.title
        info: section.items.filter(t => !t.present).length > 0 ? "tools.absent" : ""

        Text {
          width: parent.width
          text: section.modelData.blurb
          color: Theme.subtext
          font.pointSize: Theme.fontM
          wrapMode: Text.WordWrap
          bottomPadding: Theme.padS
        }

        Repeater {
          model: section.items

          delegate: Rectangle {
            id: toolRow
            required property var modelData
            width: parent.width
            height: content.implicitHeight + Theme.padS * 1.6
            radius: Theme.radius - 3
            color: toolArea.containsMouse && modelData.present ? Theme.cardHi : "transparent"

            Row {
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.leftMargin: Theme.padS
              anchors.right: parent.right
              anchors.rightMargin: Theme.padS
              spacing: Theme.padS

              StatusDot {
                state_: toolRow.modelData.present ? "ok" : "off"
                anchors.verticalCenter: parent.verticalCenter
              }

              Column {
                id: content
                width: Math.max(0, parent.width - 120 - Theme.padS * 3 - 9)
                spacing: 1
                anchors.verticalCenter: parent.verticalCenter

                Row {
                  spacing: Theme.padS
                  Text {
                    text: toolRow.modelData.name
                    color: toolRow.modelData.present ? Theme.text : Theme.disabledText
                    font.pointSize: Theme.fontM
                    font.bold: true
                  }
                  Text {
                    text: toolRow.modelData.bin
                    color: Theme.off
                    font.pointSize: Theme.fontS
                    font.family: "monospace"
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }
                Text {
                  width: parent.width
                  text: toolRow.modelData.present ? toolRow.modelData.desc : toolRow.modelData.desc + ": not installed on this machine."
                  color: toolRow.modelData.present ? Theme.subtext : Theme.disabledText
                  font.pointSize: Theme.fontS
                  wrapMode: Text.WordWrap
                }
              }

              AButton {
                label: toolRow.modelData.kind === "gui" ? "Open" : toolRow.modelData.kind === "root" ? "Manual" : "Terminal"
                compact: true
                enabled_: toolRow.modelData.present
                disabledReason: toolRow.modelData.name + " is not installed. This machine installs what it needs and nothing else, so that is usually a decision rather than an oversight. If you want it, it belongs in the configuration rather than installed by hand."
                anchors.verticalCenter: parent.verticalCenter
                onClicked: StorageStore.runTool(toolRow.modelData)
              }
            }

            MouseArea {
              id: toolArea
              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.NoButton
            }
          }
        }
      }
    }

    Card {
      width: parent.width
      title: "Elsewhere in this system"

      Text {
        width: parent.width
        text: "Two other sections cover ground next to this one, and the split is deliberate: Security owns whether the system should change, NixOS owns what it currently is, and this owns the disks and the copies of them."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }

      Row {
        spacing: Theme.padS
        AButton {
          label: "Security"
          onClicked: Nav.current = "security:overview"
        }
        AButton {
          label: "NixOS"
          onClicked: Nav.current = "nixos:overview"
        }
        AButton {
          label: "Home folder"
          onClicked: StorageStore.openIn(Quickshell.env("HOME"))
        }
      }
    }
  }
}
