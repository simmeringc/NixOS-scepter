// Store: where the disk went, and the one button that gets some of it back.
//
// The prune preview is the reason this page exists. Pruning on this machine is deliberately
// manual (no timer ever deletes a generation), and a manual policy is only followed if the
// manual act is easy and its consequence is visible before you commit to it.
import QtQuick
import qs
import qs.nixos

Flickable {
  id: flick
  contentHeight: col.implicitHeight + Theme.pad
  clip: true
  boundsBehavior: Flickable.StopAtBounds

  // NOT named gc: QML reserves that name as a property too, and the failure only
  // surfaces as a Loader error the moment the page opens.
  readonly property var prunePlan: (NixosStore.store || {}).gc || ({})
  readonly property int doomed: prunePlan.remove || 0

  Column {
    id: col
    width: flick.width
    spacing: Theme.pad

    Card {
      width: parent.width
      title: "Disk"
      info: "store.disks"
      dotState: NixosStore.health("store")

      KVRow {
        k: "Nix store"
        v: {
          var d = NixosStore.disk("/nix");
          return d.size ? (Theme.bytes(d.used) + " used, " + Theme.bytes(d.avail) + " free, on " + (d.mount || "?")) : "reading...";
        }
      }
      KVRow {
        k: "Boot partition"
        v: {
          var d = NixosStore.disk("/boot");
          if (!d.size)
            return "reading...";
          var pct = Math.round(d.used / d.size * 100);
          return Theme.bytes(d.used) + " used of " + Theme.bytes(d.size) + "  (" + pct + "%)";
        }
      }
      KVRow {
        k: "Generations"
        v: (NixosStore.generations || []).length + " on disk"
      }
    }

    Card {
      width: parent.width
      title: "Prune"
      info: "store.gc"
      dotState: flick.doomed > 0 ? "warn" : "ok"

      KVRow {
        k: "Policy"
        v: "keep the newest " + (flick.prunePlan.keep === undefined ? "?" : flick.prunePlan.keep) + ", and anything built in the last " + (flick.prunePlan.keep_since_days === undefined ? "?" : flick.prunePlan.keep_since_days) + " days"
        info: "store.policy"
        wrap: true
      }
      KVRow {
        k: "Would remove"
        v: flick.doomed + " of " + (flick.prunePlan.total === undefined ? "?" : flick.prunePlan.total) + " generations"
        vColor: flick.doomed > 0 ? Theme.warn : Theme.text
      }

      Text {
        width: parent.width
        visible: flick.doomed === 0
        text: "Nothing is old enough to remove under the current policy. This is the resting state right after a prune."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }

      Row {
        spacing: Theme.padS
        AButton {
          label: "Show what would go"
          enabled_: flick.doomed > 0
          disabledReason: "Nothing matches the prune policy right now, so there is nothing to list."
          onClicked: NixosStore.runOutput(["nixos-manager", "gc", "--dry"], "Prune preview", "Nothing is removed by this. It only lists what a prune would take.")
        }
        AButton {
          label: "Prune " + flick.doomed + " generations"
          danger: true
          enabled_: flick.doomed > 0
          disabledReason: "Nothing matches the prune policy right now."
          onClicked: NixosStore.prune(flick.doomed)
        }
      }
    }

    Card {
      width: parent.width
      title: "Closure"
      info: "store.tree"

      Text {
        width: parent.width
        text: "The current system references about " + (NixosStore.current() && NixosStore.current().size ? Theme.bytes(NixosStore.current().size) : "an unmeasured amount") + " of store paths. Almost all of it is shared with every other generation, which is why removing hundreds of them frees less than the arithmetic suggests."
        color: Theme.subtext
        font.pointSize: Theme.fontM
        wrapMode: Text.WordWrap
      }

      Row {
        spacing: Theme.padS
        AButton {
          label: "Explore with nix-tree"
          onClicked: NixosStore.tree()
        }
        AButton {
          label: NixosStore.sizesLoaded ? "sizes loaded" : "Measure every generation"
          enabled_: !NixosStore.sizesLoaded && !NixosStore.sizesLoading
          disabledReason: NixosStore.sizesLoaded ? "Already measured. The Generations page shows the numbers." : "Measuring now."
          onClicked: NixosStore.loadSizes()
        }
      }
    }
  }
}
