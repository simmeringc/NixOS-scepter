// The Airlock console: one window over the whole security suite (both plans; the
// suite carries the Airlock name). Layout: sidebar of surfaces with live health dots,
// content area loading one page per surface. All data arrives through Store
// (`airlock overview/events --json`); all actions leave through the same CLI. Launch
// via `airlock gui` or the desktop entry; QML edits go live on next launch (the
// config dir is an out-of-store symlink into ~/nixos).
import QtQuick
import Quickshell
import qs

ShellRoot {
  FloatingWindow {
    id: win
    title: "Airlock"
    implicitWidth: 1200
    implicitHeight: 780
    color: Theme.bgDeep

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

    Row {
      anchors.fill: parent

      // ---- sidebar -----------------------------------------------------------------
      Rectangle {
        id: sidebar
        width: 210
        height: parent.height
        color: Theme.bgDeep

        Column {
          anchors.fill: parent
          anchors.margins: Theme.pad
          spacing: 4

          // Wordmark + worst-state summary dot.
          Row {
            spacing: Theme.padS
            bottomPadding: Theme.pad
            StatusDot {
              state_: Store.worst().state
              anchors.verticalCenter: parent.verticalCenter
              width: 11
              height: 11
              radius: 5.5
            }
            Text {
              text: "Airlock"
              color: Theme.text
              font.pointSize: Theme.fontXL
              font.bold: true
            }
          }

          Repeater {
            model: win.pages
            delegate: Rectangle {
              required property var modelData
              width: sidebar.width - Theme.pad * 2
              height: navText.implicitHeight + Theme.padS * 2
              radius: Theme.radius - 2
              color: Nav.current === modelData.key ? Theme.card : (navArea.containsMouse ? Qt.lighter(Theme.bgDeep, 1.6) : "transparent")

              Row {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: Theme.padS
                spacing: Theme.padS

                StatusDot {
                  visible: modelData.key !== "overview" && modelData.key !== "events"
                  state_: Store.health(modelData.key)
                  anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                  id: navText
                  text: modelData.label
                  color: Nav.current === modelData.key ? Theme.text : Theme.subtext
                  font.pointSize: Theme.fontM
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

          // Refresh control + freshness, pinned under the nav.
          AButton {
            label: Store.refreshing ? "Refreshing…" : "Refresh"
            enabled_: !Store.refreshing
            onClicked: Store.refresh()
          }
          Text {
            text: Store.lastRefresh ? "as of " + new Date(Store.lastRefresh).toLocaleTimeString(Qt.locale(), "hh:mm:ss") : "loading…"
            color: Theme.subtext
            font.pointSize: Theme.fontS
          }
        }
      }

      // ---- content -----------------------------------------------------------------
      Rectangle {
        width: parent.width - sidebar.width
        height: parent.height
        color: Theme.bg
        topLeftRadius: Theme.radius

        Loader {
          anchors.fill: parent
          anchors.margins: Theme.pad
          source: win.pageFile(Nav.current)
        }
      }
    }
  }
}
