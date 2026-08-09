// Persistence: the Objective-See ports. The one number that matters is UNDECLARED —
// real files in the autostart surfaces that no flake declared. It should be zero;
// anything else is drift or an intruder and deserves the full report.
import QtQuick
import qs

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true

  readonly property var pers: (Store.overview || {}).persistence || {}

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Persistence surfaces"
      dotState: Store.health("persistence")

      KVRow {
        k: "Declared (flake-managed)"
        v: pers.declared === null || pers.declared === undefined ? "?" : String(pers.declared)
      }
      KVRow {
        k: "Undeclared"
        v: pers.undeclared === null || pers.undeclared === undefined ? "?" : String(pers.undeclared)
        vColor: pers.undeclared > 0 ? Theme.error : Theme.good
      }
      Text {
        visible: pers.undeclared > 0
        text: "Undeclared entries exist. Open the report and account for every one: each is either drift to declare in the flake, or something that installed itself."
        color: Theme.warn
        font.pointSize: Theme.fontM
        wrapMode: Text.Wrap
        width: parent.width
      }

      Repeater {
        model: pers.watches || []
        delegate: KVRow {
          required property var modelData
          k: "Watch " + modelData.unit
          v: modelData.active
          vColor: modelData.active === "active" ? Theme.text : Theme.error
        }
      }

      AButton {
        label: "Full report (declared vs undeclared)"
        onClicked: Store.term("persistence-report | ${PAGER:-less}")
      }
    }

    Card {
      width: parent.width
      title: "Alert firings"
      EventList {
        width: parent.width
        rows: Store.evFiltered("persistence", 20)
        emptyText: "no alerts this boot"
      }
    }
  }
}
