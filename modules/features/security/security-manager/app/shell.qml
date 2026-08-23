// Security Manager: one window over the whole security suite (both plans; the
// suite carries the Security Manager name). Layout: sidebar of surfaces with live health dots,
// content area loading one page per surface, and a modal layer above both for
// explanations, the candidate report, and confirmations. All data arrives through
// Store (`security-manager overview/events --json`, plus event-driven fast paths); all actions
// leave through the same CLI. Launch via `security-manager gui` (idempotent: raises an open
// app rather than starting a second one) or the desktop entry. QML edits go live
// on next launch (the config dir is an out-of-store symlink into ~/nixos).
import QtQuick
import Quickshell
import qs

ShellRoot {
  FloatingWindow {
    id: win
    title: "Security Manager"
    implicitWidth: 1240
    implicitHeight: 820
    minimumSize.width: 940
    minimumSize.height: 600
    color: Theme.bgDeep

    // Closing the window ends the process. Quickshell does not do this for you: the
    // titlebar X leaves the instance running with no window, and because `security-manager gui`
    // asks Quickshell's instance registry whether an app is open, the next launch
    // reports "already running" and raises nothing. The app then appears to stop
    // opening, permanently, until the stray process is killed.
    //
    // Not theoretical: this was found as a live zombie that had been running six hours
    // with zero windows, having eaten every `security-manager gui` since.
    //
    // The signal is `closed`; closing does not clear `visible`, so a visibility handler
    // never fires.
    onClosed: Qt.quit()

    readonly property var pages: [
      { key: "overview", label: "Overview" },
      { key: "updates", label: "Updates" },
      { key: "events", label: "Events" },
      { key: "network", label: "Network" },
      { key: "usb", label: "USB" },
      { key: "audit", label: "Audit" },
      { key: "persistence", label: "Persistence" },
      { key: "integrity", label: "Integrity" },
      { key: "privacy", label: "Privacy" },
      { key: "vault", label: "Vault" }
    ]

    function pageFile(key) {
      return key.charAt(0).toUpperCase() + key.slice(1) + "Page.qml";
    }

    function step(delta) {
      for (var i = 0; i < pages.length; i++) {
        if (pages[i].key === Nav.current) {
          Nav.current = pages[(i + delta + pages.length) % pages.length].key;
          return;
        }
      }
    }

    // Keyboard: this is a window, not a bar popup, so it takes focus and should be
    // drivable without the mouse. Escape peels one modal at a time and only quits
    // once nothing is open. It QUITS rather than hides, because a windowless instance
    // would linger and leave `security-manager gui` with nothing to raise.
    Item {
      id: keys
      anchors.fill: parent
      focus: true
      Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
          if (Modals.open)
            Modals.pop();
          else
            Qt.quit();
          event.accepted = true;
          return;
        }
        if (event.key === Qt.Key_R && (event.modifiers & Qt.ControlModifier)) {
          Store.refresh();
          event.accepted = true;
          return;
        }
        if (Modals.open)
          return; // navigation belongs to the page underneath, not the dialog
        if (event.key === Qt.Key_Q) {
          Qt.quit();
          event.accepted = true;
        } else if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
          win.step(1);
          event.accepted = true;
        } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
          win.step(-1);
          event.accepted = true;
        } else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
          var idx = event.key - Qt.Key_1;
          if (idx < win.pages.length) {
            Nav.current = win.pages[idx].key;
            event.accepted = true;
          }
        }
      }

      Row {
        anchors.fill: parent

        // ---- sidebar ---------------------------------------------------------------
        Rectangle {
          id: sidebar
          width: 210
          height: parent.height
          color: Theme.bgDeep

          Column {
            anchors.fill: parent
            anchors.margins: Theme.pad
            spacing: 3

            // Mark, wordmark, then the worst-state dot. The dot sits AFTER the name
            // so it reads as a status on the suite rather than as a bullet in front
            // of it, and every item is centered on the same line rather than sitting
            // on text baselines that do not agree.
            Item {
              width: parent.width
              height: wordmark.implicitHeight + Theme.padS
              anchors.left: parent.left

              Row {
                id: brand
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                spacing: 9

                Security ManagerMark {
                  size: Math.round(wordmark.implicitHeight * 0.82)
                  anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                  id: wordmark
                  text: "Security Manager"
                  color: Theme.text
                  font.pointSize: Theme.fontXL
                  font.bold: true
                  anchors.verticalCenter: parent.verticalCenter
                }
                StatusDot {
                  state_: Store.worst()
                  width: 9
                  height: 9
                  radius: 4.5
                  anchors.verticalCenter: parent.verticalCenter
                }
              }
            }

            Item {
              width: 1
              height: Theme.padS
            }

            Repeater {
              model: win.pages
              delegate: Rectangle {
                id: navItem
                required property var modelData
                readonly property bool active: Nav.current === modelData.key
                width: sidebar.width - Theme.pad * 2
                height: navText.implicitHeight + Theme.padS * 1.9
                radius: Theme.radius - 2
                color: active ? Theme.selection : (navArea.containsMouse ? Qt.lighter(Theme.bgDeep, 1.8) : "transparent")

                // The current page needs to be unmistakable; a flat fill of the card
                // color was not.
                Rectangle {
                  visible: navItem.active
                  width: 3
                  height: parent.height - 10
                  radius: 1.5
                  color: Theme.accent
                  anchors.left: parent.left
                  anchors.leftMargin: 2
                  anchors.verticalCenter: parent.verticalCenter
                }

                Row {
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.left: parent.left
                  anchors.leftMargin: Theme.padS + 4
                  spacing: Theme.padS

                  StatusDot {
                    visible: modelData.key !== "overview" && modelData.key !== "events"
                    state_: Store.health(modelData.key)
                    anchors.verticalCenter: parent.verticalCenter
                  }
                  Text {
                    id: navText
                    text: modelData.label
                    color: navItem.active ? Theme.text : Theme.subtext
                    font.pointSize: Theme.fontM
                    font.bold: navItem.active
                  }
                }

                MouseArea {
                  id: navArea
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: Nav.current = modelData.key
                }
              }
            }

            Item {
              width: 1
              height: Theme.pad
            }

            // Liveness. The app is event-driven: PipeWire graph changes and the
            // security journal push updates, so this says "live" rather than showing
            // a timestamp that implies the data is only as fresh as the last tick.
            Row {
              spacing: Theme.padS
              Rectangle {
                width: 7
                height: 7
                radius: 3.5
                anchors.verticalCenter: parent.verticalCenter
                color: Store.refreshing ? Theme.accent : Theme.good
                opacity: Store.refreshing ? 1 : 0.75
                Behavior on color {
                  ColorAnimation {
                    duration: 200
                  }
                }
              }
              Text {
                text: Store.refreshing ? "updating" : "live"
                color: Theme.subtext
                font.pointSize: Theme.fontS
              }
              InfoDot {
                topic: "overview.health"
                size: 13
                anchors.verticalCenter: parent.verticalCenter
              }
            }
            Text {
              text: "Ctrl+R refresh · Esc close"
              color: Theme.off
              font.pointSize: Theme.fontS
            }
          }
        }

        // ---- content ---------------------------------------------------------------
        Rectangle {
          width: parent.width - sidebar.width
          height: parent.height
          color: Theme.bg
          topLeftRadius: Theme.radius

          Column {
            anchors.fill: parent
            anchors.margins: Theme.pad
            spacing: Theme.padS

            Rectangle {
              id: errBar
              width: parent.width
              height: visible ? errText.implicitHeight + Theme.padS * 2 : 0
              visible: Store.lastError !== ""
              radius: Theme.radius - 2
              color: Theme.card
              border.color: Theme.error
              border.width: 1
              Text {
                id: errText
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: Theme.padS
                text: Store.lastError
                color: Theme.error
                font.pointSize: Theme.fontM
              }
            }

            Loader {
              id: pageLoader
              width: parent.width
              height: parent.height - (errBar.visible ? errBar.height + Theme.padS : 0)
              source: win.pageFile(Nav.current)
              onStatusChanged: {
                if (status === Loader.Error)
                  Store.lastError = "page failed to load: " + win.pageFile(Nav.current);
              }
            }
          }
        }
      }
    }

    ModalLayer {
      anchors.fill: parent
    }
  }
}
