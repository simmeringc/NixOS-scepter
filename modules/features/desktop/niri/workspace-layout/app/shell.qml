// The workspace layout manager. One surface: the live topography on the left —
// desktops as rows, workspaces as proportional strips, windows as tiles, all of it
// draggable — and the saved-layouts rail on the right, so the map visibly reacts
// while a layout restores. Suite chrome throughout (header health dot, error bar,
// keyboard contract); the single-surface shape is the style guide's own call for
// this app ("a sidebar listing one page is furniture").
//
// Everything it shows comes from `wslayout show --json` and everything it does
// leaves through the wslayout CLI or the desktops plugin's IPC (Store.qml), so the
// window is a view and never a second source of truth.
//
// Launch with `wslayout gui` (idempotent: raises an open window rather than
// starting a second) or the desktop entry. QML edits go live on next launch, no
// rebuild: the config dir is an out-of-store symlink into ~/nixos.
import QtQuick
import QtQuick.Controls
import Quickshell
import qs

ShellRoot {
  FloatingWindow {
    id: win
    title: "Workspace Layout"
    implicitWidth: 1240
    implicitHeight: 820
    minimumSize.width: 940
    minimumSize.height: 600
    color: Theme.bgDeep

    // Closing the window ends the process. Quickshell does NOT do this for you: the
    // instance keeps running with no window, and `wslayout gui` asks that same
    // registry whether an app is open, so it would report "already running" and
    // raise nothing. The signal is `closed`, not a visibility change, and it is
    // Qt.quit(): QuickshellGlobal has no quit method in 0.3.0 and the call fails
    // silently in a signal handler.
    onClosed: Qt.quit()

    Item {
      id: keys
      anchors.fill: parent
      focus: true

      Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
          // Peel one modal at a time; only quit once nothing is open, so Escape
          // never closes the window out from under an explanation being read.
          if (Modals.open)
            Modals.pop();
          else
            Qt.quit();
          event.accepted = true;
          return;
        }
        if (Modals.open)
          return;
        if (event.key === Qt.Key_Q) {
          Qt.quit();
          event.accepted = true;
        } else if (event.key === Qt.Key_R && (event.modifiers & Qt.ControlModifier)) {
          Store.refresh();
          Store.refreshPresets();
          event.accepted = true;
        } else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
          // The map-first reading of the suite's digit row: digits address
          // desktops here (there are no pages), mirroring the global chords.
          const n = event.key - Qt.Key_0;
          if (n <= Store.desktops.length) {
            Store.switchToDesktop(n);
            event.accepted = true;
          }
        }
      }

      Column {
        anchors.fill: parent
        spacing: 0

        // ---- header ---------------------------------------------------------
        Rectangle {
          width: parent.width
          height: 52
          color: Theme.bgDeep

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

            StatusDot {
              state_: Store.worst()
              anchors.verticalCenter: parent.verticalCenter

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: Modals.info("health")
              }
            }

            InfoDot {
              topic: "app"
              size: 16
              anchors.verticalCenter: parent.verticalCenter
            }

            Text {
              // Widest container first, narrowing left to right: desktops hold
              // workspaces hold windows. Same order and wording as the footer of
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
              width: Math.min(implicitWidth, 300)
            }

            Text {
              text: Store.health("stream") === "ok" ? "live" : "polling"
              color: Store.health("stream") === "ok" ? Theme.good : Theme.warn
              font.pointSize: Theme.fontS
              anchors.verticalCenter: parent.verticalCenter
            }

            AButton {
              label: "Refresh"
              anchors.verticalCenter: parent.verticalCenter
              onClicked: {
                Store.refresh();
                Store.refreshPresets();
              }
            }
          }
        }

        // ---- error bar ------------------------------------------------------
        Rectangle {
          width: parent.width
          height: visible ? errText.implicitHeight + Theme.padS * 2 : 0
          visible: Store.lastError !== ""
          color: Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.14)

          Text {
            id: errText
            anchors.left: parent.left
            anchors.right: dismiss.left
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Theme.pad
            text: Store.lastError
            color: Theme.error
            font.pointSize: Theme.fontS
            wrapMode: Text.Wrap
          }

          Text {
            id: dismiss
            anchors.right: parent.right
            anchors.rightMargin: Theme.pad
            anchors.verticalCenter: parent.verticalCenter
            text: "dismiss"
            color: Theme.subtext
            font.pointSize: Theme.fontS

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: Store.lastError = ""
            }
          }
        }

        // ---- body -----------------------------------------------------------
        Row {
          width: parent.width
          height: parent.height - 52 - (Store.lastError !== "" ? errText.implicitHeight + Theme.padS * 2 : 0)
          spacing: 0

          // The live map. Width comes from the ScrollView's own availableWidth
          // (the viewport minus whatever the scrollbar is taking) rather than from
          // walking up parents: ScrollView inserts a Flickable between itself and
          // its content, so `parent.parent` is not the row.
          Rectangle {
            width: parent.width - 300
            height: parent.height
            color: Theme.bg
            topRightRadius: Theme.radius

            ScrollView {
              id: mapScroll
              anchors.fill: parent
              contentWidth: availableWidth
              clip: true

              // Divide the height between the strips rather than fixing it. Each
              // strip also costs a header row and margins, and each desktop costs
              // a heading plus its drop zones, so those come off the top before
              // dividing. Floored at 110 so a session with many workspaces scrolls
              // instead of collapsing to slivers, and capped at 420 so two
              // workspaces on a tall screen do not become billboards.
              readonly property int stripHeight: {
                var n = Math.max(1, Store.laneCount);
                var overhead = n * 56 + Store.desktops.length * 76 + Theme.pad * 2;
                return Math.max(110, Math.min(420, (height - overhead) / n));
              }

              Column {
                id: mapCol
                width: mapScroll.availableWidth - Theme.pad * 2
                x: Theme.pad
                y: Theme.pad
                spacing: 2

                Text {
                  visible: !Store.ready
                  text: "reading layout…"
                  color: Theme.subtext
                  font.pointSize: Theme.fontM
                }

                Repeater {
                  model: Store.desktops

                  delegate: Column {
                    id: deskWrap
                    required property var modelData
                    required property int index
                    width: mapCol.width
                    spacing: 2

                    DeskGap {
                      gapIndex: deskWrap.index + 1
                      width: mapCol.width
                    }

                    DeskRow {
                      desk: deskWrap.modelData
                      width: mapCol.width
                      firstRow: deskWrap.index === 0
                      stripHeight: mapScroll.stripHeight
                      overlay: ghostLayer
                    }
                  }
                }

                DeskGap {
                  gapIndex: Store.desktops.length + 1
                  width: mapCol.width
                  visible: Store.desktops.length > 0
                }

                // Workspaces belonging to no desktop. Only rendered when there are
                // some, so the heading never sits above nothing. Their strips drag
                // (dropping one on a desktop adopts it) but nothing drops here.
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
                    desktopLabel: ""
                    width: mapCol.width
                    stripHeight: mapScroll.stripHeight
                    overlay: ghostLayer
                  }
                }
              }
            }
          }

          Rail {
            width: 300
            height: parent.height
          }
        }
      }
    }

    // Above everything, so an explanation opened from any row covers the whole
    // window rather than being clipped inside the panel it was opened from.
    ModalLayer {
      anchors.fill: parent
    }

    // The drag ghost: a small pill following the pointer with the name of what is
    // being carried. Above the modal layer is deliberate — a drag cannot start
    // while a modal is open, so the only time both exist is never.
    Item {
      id: ghostLayer
      anchors.fill: parent
      visible: DragController.active
      z: 10

      Rectangle {
        x: DragController.x + 14
        y: DragController.y + 10
        implicitWidth: ghostText.implicitWidth + Theme.padS * 2
        implicitHeight: ghostText.implicitHeight + 8
        radius: Theme.radius
        color: Theme.card
        border.color: Theme.accent
        border.width: 1
        opacity: 0.92

        Text {
          id: ghostText
          anchors.centerIn: parent
          text: DragController.label
          color: Theme.text
          font.pointSize: Theme.fontS
          font.bold: true
        }
      }
    }

  }
}
