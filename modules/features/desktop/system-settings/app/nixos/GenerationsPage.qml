// Every generation this machine has ever had, newest first. The reason the section
// exists.
//
// This page is a ListView rather than the Flickable-plus-Repeater every other page uses,
// and that is deliberate: a Repeater instantiates a delegate per row, so 333 rows means 333
// live QML objects with their own bindings before the window can paint. ListView keeps only
// what is visible. The style guide names this as the one exception.
//
// Row actions appear on hover instead of sitting on every row. Three buttons times 333 rows
// is not a table, it is a wall.
import QtQuick
import qs
import qs.nixos

Item {
  id: page

  readonly property var gens: NixosStore.generations || []

  Column {
    id: head
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    spacing: Theme.padS

    Row {
      spacing: Theme.padS
      width: parent.width

      StatusDot {
        state_: NixosStore.health("generations")
        anchors.verticalCenter: parent.verticalCenter
      }
      Text {
        text: "Generations"
        color: Theme.text
        font.pointSize: Theme.fontL
        font.bold: true
        anchors.verticalCenter: parent.verticalCenter
      }
      InfoDot {
        topic: "generations.what"
        anchors.verticalCenter: parent.verticalCenter
      }
      Item {
        width: Theme.pad
        height: 1
      }
      Text {
        text: page.gens.length + " total"
        color: Theme.subtext
        font.pointSize: Theme.fontM
        anchors.verticalCenter: parent.verticalCenter
      }
      InfoDot {
        topic: "generations.markers"
        size: 13
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    Row {
      spacing: Theme.padS
      AButton {
        label: NixosStore.sizesLoading ? "measuring..." : (NixosStore.sizesLoaded ? "sizes loaded" : "load closure sizes")
        enabled_: !NixosStore.sizesLoaded && !NixosStore.sizesLoading
        disabledReason: NixosStore.sizesLoaded ? "Already loaded. They refresh when the app reopens or after a prune." : "Currently measuring every generation, which takes about three seconds."
        compact: true
        onClicked: NixosStore.loadSizes()
      }
      InfoDot {
        topic: "generations.sizes"
        size: 13
        anchors.verticalCenter: parent.verticalCenter
      }
    }

    // Column headings, so the numbers have names.
    Item {
      width: parent.width
      height: 18
      Text {
        x: 26
        text: "gen"
        color: Theme.off
        font.pointSize: Theme.fontS
      }
      Text {
        x: 78
        text: "built"
        color: Theme.off
        font.pointSize: Theme.fontS
      }
      Text {
        x: 234
        text: "kernel"
        color: Theme.off
        font.pointSize: Theme.fontS
      }
      Text {
        x: 302
        text: "commit"
        color: Theme.off
        font.pointSize: Theme.fontS
      }
      Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: 1
        color: Theme.outline
      }
    }
  }

  ListView {
    id: list
    anchors.top: head.bottom
    anchors.topMargin: Theme.padS
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.bottom: parent.bottom
    clip: true
    model: page.gens
    boundsBehavior: Flickable.StopAtBounds
    cacheBuffer: 400

    Text {
      anchors.centerIn: parent
      visible: page.gens.length === 0
      text: NixosStore.refreshing ? "reading generations..." : "No generations found. That should be impossible; check that nixos-manager is on PATH."
      color: Theme.subtext
      font.pointSize: Theme.fontM
    }

    delegate: Rectangle {
      id: row
      required property var modelData
      width: list.width
      height: 30
      color: hover.containsMouse ? Theme.cardHi : (modelData.current ? Theme.selection : "transparent")

      // Current is filled, booted is outlined. They differ whenever you have switched and
      // not rebooted, which is most of the time on this machine.
      Rectangle {
        id: marker
        x: 6
        anchors.verticalCenter: parent.verticalCenter
        width: 9
        height: 9
        radius: 4.5
        visible: row.modelData.current || row.modelData.booted
        color: row.modelData.current ? Theme.accent : "transparent"
        border.color: Theme.accent
        border.width: row.modelData.current ? 0 : 1.5
      }

      Text {
        x: 26
        width: 48
        anchors.verticalCenter: parent.verticalCenter
        text: row.modelData.number
        color: row.modelData.current ? Theme.text : Theme.subtext
        font.pointSize: Theme.fontM
        font.bold: row.modelData.current
      }

      Text {
        x: 78
        width: 150
        anchors.verticalCenter: parent.verticalCenter
        text: NixosStore.fmtDate(row.modelData.built)
        color: Theme.subtext
        font.pointSize: Theme.fontS
      }

      Text {
        x: 234
        width: 62
        anchors.verticalCenter: parent.verticalCenter
        text: row.modelData.kernel || "-"
        color: Theme.subtext
        font.pointSize: Theme.fontS
        elide: Text.ElideRight
      }

      Text {
        x: 302
        anchors.verticalCenter: parent.verticalCenter
        // Reserve room for the size column and, while hovered, for the action buttons.
        width: Math.max(60, row.width - 302 - (actions.visible ? actions.width + Theme.pad : 96))
        text: {
          if (row.modelData.exists === false)
            return "store path collected";
          var s = row.modelData.subject || row.modelData.rev || "(no commit recorded)";
          return s + (row.modelData.dirty ? "  [dirty]" : "");
        }
        color: row.modelData.exists === false ? Theme.error : (row.modelData.subject ? Theme.text : Theme.off)
        font.pointSize: Theme.fontS
        elide: Text.ElideRight
      }

      Text {
        visible: !actions.visible && row.modelData.size
        anchors.right: parent.right
        anchors.rightMargin: Theme.padS
        anchors.verticalCenter: parent.verticalCenter
        text: Theme.bytes(row.modelData.size)
        color: Theme.off
        font.pointSize: Theme.fontS
      }

      Row {
        id: actions
        visible: hover.containsMouse
        anchors.right: parent.right
        anchors.rightMargin: Theme.padS
        anchors.verticalCenter: parent.verticalCenter
        spacing: 5
        z: 2

        AButton {
          label: "diff"
          compact: true
          enabled_: !row.modelData.current
          disabledReason: "This is the current generation. There is nothing to compare it to but itself."
          onClicked: NixosStore.diff(NixosStore.current() ? NixosStore.current().number : row.modelData.number, row.modelData.number)
        }
        AButton {
          label: "boot next"
          compact: true
          enabled_: row.modelData.exists !== false && !row.modelData.current
          disabledReason: row.modelData.exists === false ? "This generation's store path was collected. It cannot be booted." : "Already the boot default."
          onClicked: NixosStore.setBoot(row.modelData.number)
        }
        AButton {
          label: "roll back"
          compact: true
          danger: true
          enabled_: row.modelData.exists !== false && !row.modelData.current
          disabledReason: row.modelData.exists === false ? "This generation's store path was collected. It cannot be activated." : "Already running this one."
          onClicked: NixosStore.rollback(row.modelData.number)
        }
      }

      MouseArea {
        id: hover
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
      }

      Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: 1
        color: Qt.rgba(Theme.outline.r, Theme.outline.g, Theme.outline.b, 0.35)
      }
    }
  }
}
