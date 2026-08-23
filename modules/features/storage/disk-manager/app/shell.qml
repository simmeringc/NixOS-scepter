// The Disk Manager app: one window over every disk in this machine and the copies of them
// that live elsewhere. Layout is the house shape
// (subsystems/app-design/quickshell/2026-08-17_style-guide.md): sidebar of pages with live health
// dots, content area loading one page per surface, modal layer above both.
//
// All data arrives through Store (`disk-manager <cmd> --json`); all actions leave through
// the same CLI. Launch via `disk-manager gui` (idempotent: raises an open window rather than
// starting a second one) or the desktop entry. QML edits go live on next launch, no rebuild,
// because the config dir is an out-of-store symlink into ~/nixos.
//
// THE BOUNDARY AGAINST ITS TWO SIBLINGS. Security Manager owns whether the system should change.
// NixOS Manager owns what the system currently is. This owns the disks and the copies of
// them - hardware health, encryption, filesystems, backups, restore. Three applications, one
// design language, no shared code.
//
// The overlap with Security Manager's Vault page is real and deliberate for now: that page still
// shows the backup rows it has always shown. This window is the one that can also answer for
// the disks underneath them, which Security Manager structurally could not.
import QtQuick
import Quickshell
import qs

ShellRoot {
  FloatingWindow {
    id: win
    // The title is load-bearing: `disk-manager gui` finds an already-open window by matching
    // app_id org.quickshell and this exact string. Changing it breaks raise.
    title: "Disk Manager"
    implicitWidth: 1180
    implicitHeight: 800
    minimumSize.width: 900
    minimumSize.height: 560
    color: Theme.bgDeep

    // Closing the window ends the process. Quickshell does not do this for you: the titlebar
    // X leaves the instance running with no window, and because `disk-manager gui` asks
    // Quickshell's instance registry whether a window is open, the next launch reports
    // "already running" and raises nothing. The app then appears to stop opening,
    // permanently, until the stray process is killed. This cost Security Manager six hours of a
    // zombie eating every launch. The signal is `closed`; closing does not clear `visible`,
    // so a visibility handler never fires.
    onClosed: Qt.quit()

    readonly property var pages: [
      { key: "overview", label: "Overview" },
      { key: "pipeline", label: "Pipeline" },
      { key: "disks", label: "Disks" },
      { key: "vault", label: "Vault" },
      { key: "backups", label: "Backups" },
      { key: "snapshots", label: "Snapshots" },
      { key: "keys", label: "Keys" },
      { key: "tools", label: "Tools" }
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

    // Keyboard: this is a window, not a bar popup, so it takes focus and should be drivable
    // without the mouse. Escape peels one modal at a time and only quits once nothing is
    // open. It QUITS rather than hides, because a windowless instance would linger and leave
    // `disk-manager gui` with nothing to raise.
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

            // Mark, wordmark, then the worst-state dot. The dot sits AFTER the name so it
            // reads as a status on the application rather than as a bullet in front of it.
            // A green dot here means the window can be closed.
            Item {
              width: parent.width
              height: wordmark.implicitHeight + Theme.padS
              anchors.left: parent.left

              Row {
                id: brand
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                spacing: 9

                DiskMark {
                  size: Math.round(wordmark.implicitHeight * 0.82)
                  anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                  id: wordmark
                  text: "Disk"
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
            Text {
              text: "Manager"
              color: Theme.subtext
              font.pointSize: Theme.fontS
              leftPadding: 2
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
                    // Overview and Tools have no health of their own; Pipeline is a map
                    // of the whole flow, so a dot on it would just repeat the wordmark's.
                    visible: modelData.key !== "overview" && modelData.key !== "tools" && modelData.key !== "pipeline"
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

            // Liveness, and it reports TWO clocks rather than one, because they are
            // genuinely different: when this window last read, and when the root collector
            // last wrote. A fresh read of a forty-minute-old file is still forty minutes
            // old, and collapsing the two would say otherwise.
            Row {
              spacing: Theme.padS
              Rectangle {
                width: 7
                height: 7
                radius: 3.5
                anchors.verticalCenter: parent.verticalCenter
                color: Store.refreshing ? Theme.accent : (Store.stalled ? Theme.error : Theme.good)
                opacity: Store.refreshing ? 1 : 0.75
                Behavior on color {
                  ColorAnimation {
                    duration: 200
                  }
                }
              }
              Text {
                text: Store.refreshing ? "reading" : (Store.lastRefresh > 0 ? "read " + Store.fmtWhen(Store.lastRefresh / 1000) : "waiting")
                color: Theme.subtext
                font.pointSize: Theme.fontS
              }
            }
            Text {
              text: Store.collected > 0 ? "drives checked " + Store.fmtWhen(Store.collected) : "drives not checked yet"
              color: Store.collected > 0 ? Theme.subtext : Theme.warn
              font.pointSize: Theme.fontS
              width: sidebar.width - Theme.pad * 2
              elide: Text.ElideRight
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
                anchors.right: parent.right
                anchors.rightMargin: Theme.padS
                text: Store.lastError
                color: Theme.error
                font.pointSize: Theme.fontM
                wrapMode: Text.WordWrap
              }
            }

            // A Loader that fails is silent unless you make it loud (2026-08-17_style-guide.md).
            // The status handler is the difference between "that page is blank, odd" and a
            // red banner naming the file.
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
