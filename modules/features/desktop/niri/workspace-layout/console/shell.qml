// The workspace layout observer. One window: the live map on the left, saved presets
// on the right. Everything it shows comes from `wslayout show --json` and everything
// it does leaves through the same CLI (Store.qml), so the window is a view and never a
// second source of truth.
//
// Launch with `wslayout gui` (idempotent: raises an open window rather than starting a
// second) or the desktop entry. QML edits go live on next launch, no rebuild: the
// config dir is an out-of-store symlink into ~/nixos.
import QtQuick
import QtQuick.Controls
import Quickshell
import qs

ShellRoot {
  FloatingWindow {
    id: win
    title: "Workspace Layout"
    implicitWidth: 1180
    implicitHeight: 780
    minimumSize.width: 820
    minimumSize.height: 520
    color: Theme.bgDeep

    // Closing the window ends the process. Quickshell does NOT do this for you: the
    // instance keeps running with no window (verified live — after a close,
    // `qs -c wslayout-console list` still reported the pid). That zombie is worse than
    // untidy: `wslayout gui` asks that same registry whether a console is open, so it
    // would report "already running" and raise nothing, and the app would appear to
    // stop launching.
    //
    // The signal is `closed`, not a visibility change: closing the window does NOT
    // clear `visible` (an onVisibleChanged handler was tried first and never fired).
    //
    // Qt.quit(), not Quickshell.quit(): QuickshellGlobal has no quit method in 0.3.0,
    // so the latter throws "Property 'quit' ... is not a function" at runtime and the
    // process stays up. It fails silently in a signal handler, which is exactly how a
    // close-does-nothing bug hides.
    onClosed: Qt.quit()

    // Escape quits for the same reason, and is the fast way out.
    Item {
      anchors.fill: parent
      focus: true
      Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
          Qt.quit();
          event.accepted = true;
        } else if (event.key === Qt.Key_R && (event.modifiers & Qt.ControlModifier)) {
          Store.refresh();
          event.accepted = true;
        }
      }
    }

    Column {
      anchors.fill: parent
      spacing: 0

      // ---- header -------------------------------------------------------------
      Rectangle {
        width: parent.width
        height: 52
        color: Theme.bg

        Row {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          anchors.leftMargin: Theme.pad
          spacing: Theme.pad

          Text {
            text: "Workspace Layout"
            color: Theme.text
            font.pointSize: Theme.fontXL
            font.bold: true
            anchors.verticalCenter: parent.verticalCenter
          }

          Text {
            text: {
              var s = Store.stats;
              return s.lanes + " lanes · " + s.windows + " windows"
                + (s.parked > 0 ? " · " + s.parked + " parked" : "");
            }
            color: Theme.subtext
            font.pointSize: Theme.fontM
            anchors.verticalCenter: parent.verticalCenter
          }
        }

        Row {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          anchors.rightMargin: Theme.pad
          spacing: Theme.padS

          Text {
            text: Store.busy ? "working…" : Store.notice
            color: Store.busy ? Theme.accent : Theme.subtext
            font.pointSize: Theme.fontS
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            width: Math.min(implicitWidth, 320)
          }

          Button {
            text: "Refresh"
            anchors.verticalCenter: parent.verticalCenter
            onClicked: Store.refresh()
          }
        }

        Rectangle {
          anchors.bottom: parent.bottom
          width: parent.width
          height: 1
          color: Theme.outline
        }
      }

      // ---- body ---------------------------------------------------------------
      Row {
        width: parent.width
        height: parent.height - 52
        spacing: 0

        // The live map. Width comes from the ScrollView's own availableWidth (the
        // viewport minus whatever the scrollbar is taking) rather than from walking
        // up parents: ScrollView inserts a Flickable between itself and its content,
        // so `parent.parent` is not the row and the map ended up two thirds width.
        ScrollView {
          id: mapScroll
          width: parent.width - 300
          height: parent.height
          contentWidth: availableWidth
          clip: true

          Column {
            width: mapScroll.availableWidth - Theme.pad * 2
            x: Theme.pad
            y: Theme.pad
            spacing: Theme.pad

            Text {
              visible: !Store.ready
              text: "reading layout…"
              color: Theme.subtext
              font.pointSize: Theme.fontM
            }

            Repeater {
              model: Store.desktops

              delegate: Column {
                required property var modelData
                width: parent.width
                spacing: Theme.padS

                Row {
                  spacing: Theme.padS

                  Text {
                    text: "desktop " + modelData.label
                      + (modelData.display !== modelData.label ? "  (" + modelData.display + ")" : "")
                    color: modelData.active ? Theme.accent : Theme.text
                    font.pointSize: Theme.fontL
                    font.bold: true
                  }

                  Rectangle {
                    visible: modelData.active
                    anchors.verticalCenter: parent.verticalCenter
                    implicitWidth: activeLabel.implicitWidth + 10
                    implicitHeight: activeLabel.implicitHeight + 4
                    radius: 4
                    color: Theme.selection
                    Text {
                      id: activeLabel
                      anchors.centerIn: parent
                      text: "active"
                      color: Theme.accent
                      font.pointSize: Theme.fontS - 1
                    }
                  }
                }

                Repeater {
                  model: modelData.lanes

                  delegate: LaneMap {
                    required property var modelData
                    lane: modelData
                    width: parent.width
                  }
                }
              }
            }

            // Lanes belonging to no desktop. Only rendered when there are some, so
            // the heading never sits above nothing.
            Text {
              visible: Store.loose.length > 0
              text: "unassigned"
              color: Theme.text
              font.pointSize: Theme.fontL
              font.bold: true
            }

            Repeater {
              model: Store.loose

              delegate: LaneMap {
                required property var modelData
                lane: modelData
                width: parent.width
              }
            }
          }
        }

        // ---- presets ----------------------------------------------------------
        Rectangle {
          id: presetPanel
          width: 300
          height: parent.height
          color: Theme.bg

          Rectangle {
            anchors.left: parent.left
            width: 1
            height: parent.height
            color: Theme.outline
          }

          Column {
            anchors.fill: parent
            anchors.margins: Theme.pad
            spacing: Theme.padS

            Column {
              id: presetHeader
              width: parent.width
              spacing: Theme.padS

              Text {
                text: "Presets"
                color: Theme.text
                font.pointSize: Theme.fontL
                font.bold: true
              }

              Text {
                text: "Save the current arrangement, put it back later."
                color: Theme.subtext
                font.pointSize: Theme.fontS
                width: parent.width
                wrapMode: Text.Wrap
              }

              Row {
                width: parent.width
                spacing: Theme.padS

                TextField {
                  id: nameField
                  width: parent.width - saveBtn.width - Theme.padS
                  placeholderText: "name"
                  color: Theme.text
                  font.pointSize: Theme.fontS
                  onAccepted: saveBtn.save()
                }

                Button {
                  id: saveBtn
                  text: "Save"
                  enabled: nameField.text.length > 0 && !Store.busy
                  function save() {
                    if (nameField.text.length === 0)
                      return;
                    Store.capture(nameField.text, scopeAll.checked ? "all" : "");
                    nameField.text = "";
                  }
                  onClicked: save()
                }
              }

              CheckBox {
                id: scopeAll
                text: "every desktop"
                font.pointSize: Theme.fontS
                contentItem: Text {
                  text: scopeAll.text
                  color: Theme.subtext
                  font.pointSize: Theme.fontS
                  leftPadding: scopeAll.indicator.width + 4
                  verticalAlignment: Text.AlignVCenter
                }
              }

              Rectangle {
                width: parent.width
                height: 1
                color: Theme.outline
              }
            }

            ScrollView {
              id: presetScroll
              width: parent.width
              // Fill whatever the header controls above did not use. `parent.height
              // - y` looked equivalent and is not: y is only correct after the
              // Column has laid out, so the list got a stale height on first paint.
              height: presetPanel.height - Theme.pad * 2 - presetHeader.height - Theme.padS
              contentWidth: availableWidth
              clip: true

              Column {
                width: presetScroll.availableWidth
                spacing: Theme.padS

                Text {
                  visible: Store.presets.length === 0
                  text: "Nothing saved yet."
                  color: Theme.disabledText
                  font.pointSize: Theme.fontS
                }

                Repeater {
                  model: Store.presets

                  delegate: Rectangle {
                    required property var modelData
                    width: parent.width
                    implicitHeight: entry.implicitHeight + Theme.padS * 2
                    radius: Theme.radius
                    color: Theme.card
                    border.color: Theme.outline
                    border.width: 1

                    Column {
                      id: entry
                      anchors.left: parent.left
                      anchors.right: parent.right
                      anchors.top: parent.top
                      anchors.margins: Theme.padS
                      spacing: 2

                      Text {
                        text: modelData.preset
                        color: Theme.text
                        font.pointSize: Theme.fontM
                        font.bold: true
                        width: parent.width
                        elide: Text.ElideRight
                      }

                      Text {
                        text: modelData.windows + " windows · " + modelData.lanes + " lanes"
                          + "  ·  desktop " + modelData.scope
                        color: Theme.subtext
                        font.pointSize: Theme.fontS
                        width: parent.width
                        elide: Text.ElideRight
                      }

                      Text {
                        text: String(modelData.saved).slice(0, 16).replace("T", " ")
                        color: Theme.disabledText
                        font.pointSize: Theme.fontS - 1
                      }

                      Row {
                        spacing: Theme.padS
                        topPadding: 4

                        Button {
                          text: "Restore"
                          enabled: !Store.busy
                          onClicked: Store.restore(modelData.preset)
                        }

                        Button {
                          text: "Delete"
                          enabled: !Store.busy
                          onClicked: Store.remove(modelData.preset)
                        }
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
