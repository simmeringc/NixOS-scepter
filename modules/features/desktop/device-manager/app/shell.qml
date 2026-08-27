// Device Manager: one window over the glass (subsystems/device-management/
// 2026-08-18_display-manager-design.md). Layout: sidebar of surfaces with live health
// dots, content area loading one page per surface, and a modal layer above both for
// explanations and confirmations. All data arrives through Store
// (`device-manager overview --json`, plus event-driven fast paths); all actions
// leave through the same CLI. Launch via `device-manager gui` (idempotent: raises an
// open app rather than starting a second one) or the desktop entry. QML edits go live
// on next launch (the config dir is an out-of-store symlink into ~/nixos).
import QtQuick
import Quickshell
import qs

ShellRoot {
  FloatingWindow {
    id: win
    title: "Device Manager"
    implicitWidth: 1240
    implicitHeight: 820
    minimumSize.width: 940
    minimumSize.height: 600
    color: Theme.bgDeep

    // Closing the window ends the process. Quickshell does not do this for you: the
    // titlebar X leaves the instance running with no window, and `device-manager
    // gui` would then report "already running" and raise nothing, forever. The
    // signal is `closed`; closing does not clear `visible`.
    onClosed: Qt.quit()

    // Sidebar sections: the periphery grouped by kind. `group` starts a labeled
    // section at the first page that carries a new value; Overview stands alone
    // above them, being the whole app's rollup rather than any one kind's.
    readonly property var pages: [
      { key: "overview", label: "Overview", group: "" },
      { key: "layout", label: "Layout", group: "Video" },
      { key: "brightness", label: "Brightness", group: "Video" },
      { key: "color", label: "Color", group: "Video" },
      { key: "typography", label: "Typography", group: "Video" },
      { key: "streaming", label: "Streaming", group: "Video" },
      { key: "sound", label: "Output", group: "Audio" },
      { key: "microphone", label: "Input", group: "Audio" },
      { key: "bluetooth", label: "Devices", group: "Bluetooth" }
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
    // once nothing is open. It QUITS rather than hides, because a windowless
    // instance would linger and leave `device-manager gui` with nothing to raise.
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

        // ---- sidebar -------------------------------------------------------------
        Rectangle {
          id: sidebar
          width: 210
          height: parent.height
          color: Theme.bgDeep

          Column {
            anchors.fill: parent
            anchors.margins: Theme.pad
            spacing: 3

            // Wordmark, then the worst-state dot. The dot sits AFTER the name so it
            // reads as a status on the suite rather than as a bullet in front of it.
            Item {
              width: parent.width
              height: wordmark.implicitHeight + Theme.padS

              Row {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                spacing: 9

                Text {
                  id: wordmark
                  text: "Device Manager"
                  color: Theme.text
                  font.pointSize: Theme.fontL
                  font.bold: true
                  anchors.verticalCenter: parent.verticalCenter
                }
                StatusDot {
                  state_: Store.worst()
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
              delegate: Column {
                id: navEntry
                required property var modelData
                required property int index
                // A section header above the first page of each new group.
                readonly property bool startsGroup: modelData.group !== "" && (index === 0 || win.pages[index - 1].group !== modelData.group)
                width: sidebar.width - Theme.pad * 2
                spacing: 0

                Text {
                  visible: navEntry.startsGroup
                  text: navEntry.modelData.group.toUpperCase()
                  color: Theme.off
                  font.pointSize: Theme.fontS
                  font.bold: true
                  font.letterSpacing: 1
                  topPadding: Theme.padS + 2
                  bottomPadding: 3
                  leftPadding: Theme.padS + 4
                }

                Rectangle {
                id: navItem
                readonly property var modelData: navEntry.modelData
                readonly property bool active: Nav.current === modelData.key
                width: sidebar.width - Theme.pad * 2
                height: navText.implicitHeight + Theme.padS * 1.9
                radius: Theme.radius - 2
                color: active ? Theme.selection : (navArea.containsMouse ? Qt.lighter(Theme.bgDeep, 1.8) : "transparent")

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
                    visible: modelData.key !== "overview"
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
                  onClicked: Nav.current = navItem.modelData.key
                }
                }
              }
            }

            Item {
              width: 1
              height: Theme.pad
            }

            // Liveness. Event-driven (drm uevents, the sunshine log follow), so this
            // says "live" rather than a timestamp implying poll-freshness.
            Row {
              spacing: Theme.padS
              Rectangle {
                width: 7
                height: 7
                radius: 3.5
                anchors.verticalCenter: parent.verticalCenter
                color: Store.slowRefresh ? Theme.accent : Theme.good
                opacity: Store.slowRefresh ? 1 : 0.75
                Behavior on color {
                  ColorAnimation {
                    duration: 200
                  }
                }
              }
              Text {
                text: Store.slowRefresh ? "updating" : "live"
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

        // ---- content -------------------------------------------------------------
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
