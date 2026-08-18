// The NixOS Manager console: one window over system composition and generations. Layout is
// the house shape (subsystems/app-design/quickshell/style-guide.md §2): sidebar of pages with live
// health dots, content area loading one page per surface, modal layer above both.
//
// All data arrives through Store (`nixos-manager <cmd> --json`); all actions leave through
// the same CLI. Launch via `nixos-manager gui` (idempotent: raises an open console rather
// than starting a second one) or the desktop entry. QML edits go live on next launch, no
// rebuild, because the config dir is an out-of-store symlink into ~/nixos.
//
// This is NOT the security console. Airlock owns whether the system should change; this
// owns what it currently is. Two applications, one design language, no shared code.
import QtQuick
import Quickshell
import qs

ShellRoot {
  FloatingWindow {
    id: win
    // The title is load-bearing: `nixos-manager gui` finds an already-open window by
    // matching app_id org.quickshell and this exact string. Changing it breaks raise.
    title: "NixOS Manager"
    implicitWidth: 1180
    implicitHeight: 800
    minimumSize.width: 900
    minimumSize.height: 560
    color: Theme.bgDeep

    // Closing the window ends the process. Quickshell does not do this for you: the
    // titlebar X leaves the instance running with no window, and because `nixos-manager
    // gui` asks Quickshell's instance registry whether a console is open, the next launch
    // reports "already running" and raises nothing. The console then appears to stop
    // opening, permanently, until the stray process is killed. This cost Airlock six hours
    // of a zombie eating every launch. The signal is `closed`; closing does not clear
    // `visible`, so a visibility handler never fires.
    onClosed: Qt.quit()

    readonly property var pages: [
      { key: "overview", label: "Overview" },
      { key: "generations", label: "Generations" },
      { key: "store", label: "Store" },
      { key: "flake", label: "Flake" },
      { key: "search", label: "Search" }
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
    // open. It QUITS rather than hides, because a windowless instance would linger and
    // leave `nixos-manager gui` with nothing to raise.
    //
    // The single-letter shortcuts are safe next to the Search page's text field: QML
    // delivers keys to the focused item first and propagates upward only if it declines
    // them, so a focused TextInput eats every printable key before this handler sees it.
    // Escape and Ctrl+R are not accepted by TextInput and still arrive here.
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
            Item {
              width: parent.width
              height: wordmark.implicitHeight + Theme.padS
              anchors.left: parent.left

              Row {
                id: brand
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                spacing: 9

                ManagerMark {
                  size: Math.round(wordmark.implicitHeight * 0.82)
                  anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                  id: wordmark
                  text: "NixOS"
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

                // The current page needs to be unmistakable; a flat fill of the card color
                // was not enough in the other console and will not be here either.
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
                    visible: modelData.key !== "overview" && modelData.key !== "search"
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

            // Liveness. This console polls on a slow timer rather than following events,
            // because nothing here changes without the user having caused it, so it shows
            // when the snapshot was taken rather than claiming to be live.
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
                text: Store.refreshing ? "reading" : (Store.lastRefresh > 0 ? "read " + Theme.ago(Store.lastRefresh / 1000) : "waiting")
                color: Theme.subtext
                font.pointSize: Theme.fontS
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
                  Store.lastError = "console page failed to load: " + win.pageFile(Nav.current);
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
