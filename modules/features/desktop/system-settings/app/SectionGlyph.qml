// One drawn glyph per rail entry: gear, diamond, platters, spinner, monitor, grid.
// Drawn from rectangles for the same reason InfoDot and SettingsMark are: at rail
// size a font renders whatever it likes, and rectangles land where they are told.
// Color comes from the caller — the rail tints the glyph by selection state — so
// nothing in here reads Theme, and the overview gear replicates SettingsMark's
// proportions instead of instantiating it, which hardcodes the accent.
import QtQuick

Item {
  id: root
  property string kind: ""
  property real size: 20
  property color color: "#ffffff"

  implicitWidth: size
  implicitHeight: size

  // ---- overview: the gear, SettingsMark's proportions in the caller's color ------
  Item {
    anchors.fill: parent
    visible: root.kind === "overview"

    Repeater {
      model: root.kind === "overview" ? 8 : 0

      delegate: Rectangle {
        id: tooth
        required property int index
        width: root.size * 0.16
        height: root.size * 0.20
        radius: width * 0.35
        color: root.color
        x: (root.size - width) / 2
        y: 0
        transform: Rotation {
          origin.x: tooth.width / 2
          origin.y: root.size / 2
          angle: tooth.index * 45
        }
      }
    }

    Rectangle {
      width: root.size * 0.68
      height: width
      radius: width / 2
      anchors.centerIn: parent
      color: "transparent"
      border.color: root.color
      border.width: Math.max(1.3, root.size * 0.11)
    }
  }

  // ---- security: a diamond with a solid center ----------------------------------
  Item {
    anchors.fill: parent
    visible: root.kind === "security"

    Rectangle {
      anchors.centerIn: parent
      width: root.size * 0.62
      height: width
      rotation: 45
      color: "transparent"
      border.color: root.color
      border.width: 2
    }

    Rectangle {
      anchors.centerIn: parent
      width: root.size * 0.20
      height: width
      rotation: 45
      color: root.color
    }
  }

  // ---- storage: three stacked platters ------------------------------------------
  Column {
    anchors.centerIn: parent
    visible: root.kind === "storage"
    spacing: root.size * 0.10

    Repeater {
      model: root.kind === "storage" ? 3 : 0

      delegate: Rectangle {
        width: root.size * 0.80
        height: root.size * 0.20
        radius: height / 2
        color: root.color
      }
    }
  }

  // ---- nixos: a six-armed spinner, arms offset outward from center --------------
  Item {
    anchors.fill: parent
    visible: root.kind === "nixos"

    Repeater {
      model: root.kind === "nixos" ? 6 : 0

      delegate: Rectangle {
        id: arm
        required property int index
        width: root.size * 0.125
        height: root.size * 0.40
        radius: width / 2
        color: root.color
        x: (root.size - width) / 2
        y: 0
        transform: Rotation {
          origin.x: arm.width / 2
          origin.y: root.size / 2
          angle: arm.index * 60
        }
      }
    }
  }

  // ---- devices: a monitor on its stand ------------------------------------------
  Column {
    anchors.centerIn: parent
    visible: root.kind === "devices"
    spacing: root.size * 0.05

    Rectangle {
      width: root.size * 0.80
      height: root.size * 0.55
      radius: 2
      color: "transparent"
      border.color: root.color
      border.width: Math.max(1.3, root.size * 0.09)
      anchors.horizontalCenter: parent.horizontalCenter
    }

    Rectangle {
      width: root.size * 0.30
      height: root.size * 0.10
      radius: height / 2
      color: root.color
      anchors.horizontalCenter: parent.horizontalCenter
    }
  }

  // ---- workspaces: a 2x2 grid of cells ------------------------------------------
  Grid {
    anchors.centerIn: parent
    visible: root.kind === "workspaces"
    columns: 2
    spacing: root.size * 0.10

    Repeater {
      model: root.kind === "workspaces" ? 4 : 0

      delegate: Rectangle {
        width: root.size * 0.35
        height: width
        radius: 2
        color: root.color
      }
    }
  }
}
