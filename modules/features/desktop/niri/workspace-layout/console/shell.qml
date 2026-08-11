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
          // Peel one modal at a time; only quit once nothing is open, so Escape never
          // closes the window out from under an explanation you were reading.
          if (Modals.open)
            Modals.pop();
          else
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

          InfoDot {
            topic: "app"
            size: 16
            anchors.verticalCenter: parent.verticalCenter
          }


          Text {
            // Widest container first, narrowing left to right: desktops hold
            // workspaces hold windows. Same order and same wording as the footer of
            // `wslayout show`, so the two readouts of one machine agree.
            text: {
              var s = Store.stats;
              var d = s.desktops || 0;
              return d + (d === 1 ? " desktop · " : " desktops · ")
                + s.lanes + (s.lanes === 1 ? " workspace · " : " workspaces · ")
                + s.windows + (s.windows === 1 ? " window" : " windows")
                + (s.parked > 0 ? " · " + s.parked + " off-screen" : "");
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

          // Divide the height between the strips rather than fixing it. Each strip
          // also costs a header row and margins, and each desktop costs a heading, so
          // those come off the top before dividing. Floored at 120 so a session with
          // many workspaces scrolls instead of collapsing to slivers, and capped at
          // 420 so two workspaces on a tall screen do not become billboards.
          readonly property int stripHeight: {
            var n = Math.max(1, Store.laneCount);
            var overhead = n * 46 + Store.desktops.length * 34 + Theme.pad * 2;
            return Math.max(120, Math.min(420, (height - overhead) / n));
          }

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
                id: deskGroup
                required property var modelData
                required property int index
                width: parent.width
                spacing: Theme.padS

                Row {
                  spacing: Theme.padS
                  height: deskName.implicitHeight

                  Text {
                    id: deskName
                    // The desktop's own name. The model already falls back to
                    // "Desktop 1" when nobody has named it, so a bare counter never
                    // shows up here on its own.
                    text: modelData.display
                    color: modelData.active ? Theme.accent : Theme.text
                    font.pointSize: Theme.fontL
                    font.bold: true
                    anchors.verticalCenter: parent.verticalCenter

                    MouseArea {
                      anchors.fill: parent
                      cursorShape: Qt.PointingHandCursor
                      onDoubleClicked: Modals.prompt({
                        title: "Rename desktop",
                        body: "The name only. Its index stays in front of it, here and on the bar.",
                        // Seeds the bare name, never `display`: display already
                        // carries the "1 - " prefix, and committing that back would
                        // store the index inside the name and render "1 - 1 - foo".
                        value: deskGroup.modelData.name,
                        placeholder: "Desktop",
                        run: function (name) {
                          Store.renameDesktop(deskGroup.modelData.position, name);
                        }
                      })
                    }
                  }

                  InfoDot {
                    topic: "desktop"
                    anchors.verticalCenter: parent.verticalCenter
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
                      text: "on screen"
                      color: Theme.accent
                      font.pointSize: Theme.fontS - 1
                    }
                  }

                  Text {
                    visible: !modelData.active
                    text: "off-screen until you switch to it"
                    color: Theme.disabledText
                    font.pointSize: Theme.fontS
                    anchors.verticalCenter: parent.verticalCenter
                  }
                }

                Repeater {
                  model: modelData.lanes

                  delegate: LaneMap {
                    required property var modelData
                    required property int index
                    lane: modelData
                    width: parent.width
                    showColumnHelp: deskGroup.index === 0 && index === 0
                    stripHeight: mapScroll.stripHeight
                  }
                }
              }
            }

            // Workspaces belonging to no desktop. Only rendered when there are some,
            // so the heading never sits above nothing.
            Row {
              visible: Store.loose.length > 0
              spacing: Theme.padS

              Text {
                text: "Not in a desktop"
                color: Theme.text
                font.pointSize: Theme.fontL
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
              }

              InfoDot {
                topic: "desktop"
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Repeater {
              model: Store.loose

              delegate: LaneMap {
                required property var modelData
                lane: modelData
                width: parent.width
                stripHeight: mapScroll.stripHeight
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

              Row {
                spacing: Theme.padS

                Text {
                  text: "Saved layouts"
                  color: Theme.text
                  font.pointSize: Theme.fontL
                  font.bold: true
                  anchors.verticalCenter: parent.verticalCenter
                }

                InfoDot {
                  topic: "presets"
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              Text {
                text: "Save how your windows are arranged now, and put them back later."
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
                text: "every desktop, not just this one"
                font.pointSize: Theme.fontS
                contentItem: Text {
                  text: scopeAll.text
                  color: Theme.subtext
                  font.pointSize: Theme.fontS
                  leftPadding: scopeAll.indicator.width + 4
                  verticalAlignment: Text.AlignVCenter
                  wrapMode: Text.Wrap
                }
              }

              Row {
                spacing: 4

                Text {
                  text: "Saved into the nixos repo"
                  color: Theme.disabledText
                  font.pointSize: Theme.fontS - 1
                  anchors.verticalCenter: parent.verticalCenter
                }

                InfoDot {
                  topic: "presets.storage"
                  size: 12
                  anchors.verticalCenter: parent.verticalCenter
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
                        // Same nouns and same order as the header: workspaces, then
                        // windows. "all" is the scope word `capture --all` writes, so
                        // it is spelled out rather than shown as a bare token.
                        text: modelData.lanes + (modelData.lanes === 1 ? " workspace · " : " workspaces · ")
                          + modelData.windows + (modelData.windows === 1 ? " window" : " windows")
                          + "  ·  " + (modelData.scope === "all" ? "every desktop" : "desktop " + modelData.scope)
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

    // Above everything, so an explanation opened from any row covers the whole window
    // rather than being clipped inside the panel it was opened from.
    ModalLayer {}
  }
}
