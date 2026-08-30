// Layout: the output coordinate plane, drawn as two honest pictures instead of one
// misleading one. A literal map of this machine would be 99 percent empty: the desk
// sits at the origin and the parked outputs are 20000 pixels away on purpose. So the
// desk cluster is drawn to scale, and the parked outputs sit on a labeled shelf with
// their true coordinates, which is what they actually are: not places, just "away".
// Every action here is a session-temporary niri move (Docs: layout.temporary).
import QtQuick
import qs
import qs.devices

Flickable {
  id: page
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  contentHeight: col.implicitHeight + Theme.pad

  // Outputs whose logical position is near the origin are the desk; the rest are
  // parked or stranded far away (which is where niri default-places a hotplug).
  readonly property var deskList: DeviceStore.outputList().filter(o => o.logical && o.logical.x < 10000 && o.logical.y < 10000)
  readonly property var awayList: DeviceStore.outputList().filter(o => !o.logical || o.logical.x >= 10000 || o.logical.y >= 10000)

  Column {
    id: col
    width: parent.width
    spacing: Theme.pad

    Text {
      text: "Layout"
      color: Theme.text
      font.pointSize: Theme.fontXL
      font.bold: true
    }

    Card {
      title: "The desk"
      info: "layout.plane"
      constrain: false
      width: parent.width

      // To-scale map of the reachable cluster. Scale fits the cluster's bounding box
      // into the card; each output is a tile at its true proportion and position.
      Item {
        id: map
        width: parent.width
        height: 300

        readonly property real minX: page.deskList.reduce((a, o) => Math.min(a, o.logical.x), 1e9)
        readonly property real minY: page.deskList.reduce((a, o) => Math.min(a, o.logical.y), 1e9)
        readonly property real maxX: page.deskList.reduce((a, o) => Math.max(a, o.logical.x + o.logical.width), 0)
        readonly property real maxY: page.deskList.reduce((a, o) => Math.max(a, o.logical.y + o.logical.height), 0)
        readonly property real fit: page.deskList.length === 0 ? 1 : Math.min((width - 20) / Math.max(1, maxX - minX), (height - 20) / Math.max(1, maxY - minY))

        Repeater {
          model: page.deskList
          delegate: Rectangle {
            id: tile
            required property var modelData
            x: 10 + (modelData.logical.x - map.minX) * map.fit
            y: 10 + (modelData.logical.y - map.minY) * map.fit
            width: modelData.logical.width * map.fit
            height: modelData.logical.height * map.fit
            radius: 4
            color: modelData.role === "primary" ? Theme.selection : Theme.bgDeep
            border.color: modelData.role === "unknown" ? Theme.warn : Theme.outline
            border.width: modelData.role === "primary" ? 2 : 1

            Column {
              anchors.centerIn: parent
              spacing: 2
              Text {
                text: tile.modelData.name
                color: Theme.text
                font.pointSize: Theme.fontM
                font.bold: true
                anchors.horizontalCenter: parent.horizontalCenter
              }
              Text {
                text: DeviceStore.fmtMode(tile.modelData)
                color: Theme.subtext
                font.pointSize: Theme.fontS
                anchors.horizontalCenter: parent.horizontalCenter
              }
              Text {
                visible: tile.modelData.role !== "primary"
                text: tile.modelData.role
                color: tile.modelData.role === "unknown" ? Theme.warn : Theme.subtext
                font.pointSize: Theme.fontS
                anchors.horizontalCenter: parent.horizontalCenter
              }
            }

            // Park is the only sane move for a non-primary output that is adjacent;
            // hover-only per the guide (a button per tile is a wall).
            AButton {
              visible: tileArea.containsMouse && tile.modelData.role !== "primary"
              label: "Park"
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              anchors.margins: 4
              onClicked: Modals.confirm({
                title: "Park " + tile.modelData.name,
                body: "Moves it to its declared far corner, out of pointer reach. Session-temporary.",
                actionLabel: "Park",
                run: function () {
                  DeviceStore.park(tile.modelData.name);
                }
              })
            }

            MouseArea {
              id: tileArea
              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.NoButton
            }
          }
        }

        Text {
          visible: page.deskList.length === 0
          anchors.centerIn: parent
          text: "No outputs near the origin. That would be a very strange desk."
          color: Theme.subtext
          font.pointSize: Theme.fontM
        }
      }
    }

    Card {
      title: "Away (parked and stranded)"
      info: "layout.parking"
      constrain: false
      width: parent.width
      visible: page.awayList.length > 0

      Column {
        width: parent.width
        spacing: Theme.padS

        Repeater {
          model: page.awayList
          delegate: Rectangle {
            id: shelfRow
            required property var modelData
            width: parent.width
            height: rowContent.implicitHeight + Theme.padS * 2
            radius: Theme.radius - 3
            color: shelfArea.containsMouse ? Theme.cardHi : Theme.bgDeep

            Row {
              id: rowContent
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.leftMargin: Theme.padS
              spacing: Theme.pad

              StatusDot {
                state_: shelfRow.modelData.role === "unknown" ? "warn" : "off"
                anchors.verticalCenter: parent.verticalCenter
              }
              Text {
                text: shelfRow.modelData.name
                color: Theme.text
                font.pointSize: Theme.fontM
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
              }
              Text {
                // An output turned off has logical: null - it still belongs on the
                // shelf, labeled as disabled rather than dereferenced into a blank.
                text: (shelfRow.modelData.role === "unknown" ? (shelfRow.modelData.make + " " + shelfRow.modelData.model) : shelfRow.modelData.role) + " · " + DeviceStore.fmtMode(shelfRow.modelData) + " · " + (shelfRow.modelData.logical ? ("at " + shelfRow.modelData.logical.x + "," + shelfRow.modelData.logical.y) : "disabled (no desktop)")
                color: Theme.subtext
                font.pointSize: Theme.fontM
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Row {
              visible: shelfArea.containsMouse
              anchors.right: parent.right
              anchors.rightMargin: Theme.padS
              anchors.verticalCenter: parent.verticalCenter
              spacing: Theme.padS

              AButton {
                label: "Snap to desk"
                onClicked: Modals.confirm({
                  title: "Snap " + shelfRow.modelData.name + " to the desk",
                  body: "Places it against the primary's right edge so the pointer can slide over. Session-temporary; a niri restart undoes it.",
                  actionLabel: "Snap",
                  run: function () {
                    DeviceStore.snap(shelfRow.modelData.name);
                  }
                })
              }
            }

            MouseArea {
              id: shelfArea
              anchors.fill: parent
              hoverEnabled: true
              acceptedButtons: Qt.NoButton
            }
          }
        }
      }
    }

    Card {
      title: "About placement"
      info: "layout.temporary"
      width: parent.width
      Text {
        width: parent.width
        text: "Everything on this page is a niri msg call: session-temporary, gone at the next niri restart, never written to config.kdl. Permanent arrangements are a deliberate config.kdl edit."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
      }
    }
  }
}
