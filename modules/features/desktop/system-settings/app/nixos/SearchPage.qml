// Search: the three questions that otherwise send you to a browser.
//
// The field is a bare TextInput rather than a QtQuick.Controls TextField. Controls drags in
// a whole styling system to draw a rectangle with a cursor in it, and every other control in
// the suite is hand-drawn against Theme anyway. This keeps the dependency surface at
// QtQuick and the look consistent.
//
// The query is passed to the CLI as an argv element, never interpolated into a shell
// string. It is user input, and `sh -c` around user input is an injection even when there
// is only one user.
import QtQuick
import qs
import qs.nixos

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  property string mode: "packages"

  readonly property var modes: [
    { key: "packages", label: "Packages and options", hint: "firefox, or services.openssh", info: "search.packages" },
    { key: "locate", label: "Which package has this file", hint: "bin/ld, or libssl.so", info: "search.locate" },
    { key: "why", label: "Why is this in my system", hint: "a package name or a /nix/store path", info: "search.why" }
  ]

  function currentMode() {
    for (var i = 0; i < modes.length; i++)
      if (modes[i].key === mode)
        return modes[i];
    return modes[0];
  }

  function run() {
    var q = field.text.trim();
    if (q === "")
      return;
    var m = currentMode();
    NixosStore.runOutput(["nixos-manager", m.key === "packages" ? "search" : m.key, q], m.label, q);
  }

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Look something up"
      info: flick.currentMode().info

      Row {
        spacing: Theme.padS
        Repeater {
          model: flick.modes
          delegate: AButton {
            required property var modelData
            label: modelData.label
            accent: flick.mode === modelData.key
            compact: true
            onClicked: {
              flick.mode = modelData.key;
              field.forceActiveFocus();
            }
          }
        }
      }

      Rectangle {
        width: parent.width
        height: 34
        radius: Theme.radius - 2
        color: Theme.bg
        border.color: field.activeFocus ? Theme.accent : Theme.outline
        border.width: 1

        TextInput {
          id: field
          anchors.fill: parent
          anchors.leftMargin: Theme.padS
          anchors.rightMargin: Theme.padS
          verticalAlignment: TextInput.AlignVCenter
          color: Theme.text
          font.pointSize: Theme.fontM
          selectByMouse: true
          selectionColor: Theme.selection
          selectedTextColor: Theme.text
          clip: true
          onAccepted: flick.run()

          Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: field.text === ""
            text: flick.currentMode().hint
            color: Theme.off
            font.pointSize: Theme.fontM
          }
        }
      }

      Row {
        spacing: Theme.padS
        AButton {
          label: "Search"
          accent: true
          enabled_: field.text.trim() !== ""
          disabledReason: "Type something to look for first."
          onClicked: flick.run()
        }
        Text {
          anchors.verticalCenter: parent.verticalCenter
          text: "Enter also runs it. Results open in a pane you can scroll."
          color: Theme.off
          font.pointSize: Theme.fontS
        }
      }
    }

    Card {
      width: parent.width
      title: "What each one asks"

      KVRow {
        k: "Packages"
        v: "the same index search.nixos.org uses (nh search)"
        info: "search.packages"
        wrap: true
      }
      KVRow {
        k: "File to package"
        v: "a local index of every path in nixpkgs (nix-locate)"
        info: "search.locate"
        wrap: true
      }
      KVRow {
        k: "Why is it here"
        v: "the shortest dependency chain from this system to it (nix why-depends)"
        info: "search.why"
        wrap: true
      }
    }
  }
}
