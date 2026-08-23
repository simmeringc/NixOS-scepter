// One saved layout: what it is, the shape at a glance, and every verb it takes.
// The exact window-by-window contents are one click away behind Preview, which
// names precisely what a restore would move and launch — this page carries the
// identity, not the inventory.
import QtQuick
import qs

Flickable {
  id: page
  clip: true
  boundsBehavior: Flickable.StopAtBounds
  contentHeight: col.implicitHeight + Theme.pad

  readonly property string name: Nav.current.indexOf("layout:") === 0 ? Nav.current.slice(7) : ""
  readonly property var preset: {
    for (var i = 0; i < Store.presets.length; i++) {
      if (String(Store.presets[i].preset) === name)
        return Store.presets[i];
    }
    return null;
  }
  readonly property bool foreignHost: {
    if (preset === null || !preset.host || String(preset.host) === "")
      return false;
    return Store.model && Store.model.host ? String(preset.host) !== String(Store.model.host) : false;
  }

  Text {
    visible: page.preset === null
    anchors.centerIn: parent
    text: "This layout is gone."
    color: Theme.disabledText
    font.pointSize: Theme.fontM
  }

  Column {
    id: col
    visible: page.preset !== null
    width: Math.min(560, page.width)
    spacing: Theme.padS

    Row {
      spacing: Theme.padS

      Text {
        text: page.name
        color: Theme.text
        font.pointSize: Theme.fontXL
        font.bold: true
        anchors.verticalCenter: parent.verticalCenter
      }

      InfoDot {
        topic: "presets"
        anchors.verticalCenter: parent.verticalCenter
      }

      Rectangle {
        visible: page.foreignHost
        implicitWidth: hostText.implicitWidth + 10
        implicitHeight: hostText.implicitHeight + 4
        radius: 4
        color: Qt.rgba(Theme.warn.r, Theme.warn.g, Theme.warn.b, 0.18)
        anchors.verticalCenter: parent.verticalCenter

        Text {
          id: hostText
          anchors.centerIn: parent
          text: "from " + (page.preset ? String(page.preset.host || "") : "")
          color: Theme.warn
          font.pointSize: Theme.fontS - 1
        }
      }
    }

    Text {
      text: {
        var p = page.preset || {};
        var l = p.lanes || 0;
        var w = p.windows || 0;
        return l + (l === 1 ? " workspace · " : " workspaces · ")
          + w + (w === 1 ? " window" : " windows")
          + "  ·  " + (p.scope === "all" ? "every desktop" : "desktop " + p.scope)
          + "  ·  saved " + String(p.saved || "").slice(0, 16).replace("T", " ");
      }
      color: Theme.subtext
      font.pointSize: Theme.fontS
      width: col.width
      wrapMode: Text.Wrap
    }

    Item {
      width: 1
      height: 2
    }

    MiniMap {
      shape: page.preset && page.preset.shape ? page.preset.shape : ({})
    }

    Item {
      width: 1
      height: Theme.padS
    }

    Flow {
      width: col.width
      spacing: Theme.padS

      AButton {
        label: "Restore"
        accent: true
        enabled_: !Store.busy
        onClicked: Modals.confirm({
                                    title: "Restore \"" + page.name + "\"?",
                                    body: "Windows already open are moved into place; anything missing is launched with the command recorded when this layout was saved.",
                                    detail: page.foreignHost ? "Saved on " + page.preset.host + " — displays and workspace names may not match this machine." : "",
                                    actionLabel: "Restore",
                                    run: function () {
                                      Store.restore(page.name);
                                    }
                                  })
      }

      AButton {
        label: "Preview"
        enabled_: !Store.busy
        onClicked: Store.plan(page.name)
      }

      AButton {
        label: "Place only"
        enabled_: !Store.busy
        onClicked: Modals.confirm({
                                    title: "Place \"" + page.name + "\"?",
                                    body: "Only what is already open is moved into place. Nothing is launched.",
                                    actionLabel: "Place",
                                    run: function () {
                                      Store.restorePlace(page.name);
                                    }
                                  })
      }

      AButton {
        label: "Update from current"
        enabled_: !Store.busy
        onClicked: Modals.confirm({
                                    title: "Overwrite \"" + page.name + "\" with the current arrangement?",
                                    body: page.preset && page.preset.scope === "all" ? "Recaptures every desktop, replacing what this layout held." : "Recaptures desktop " + (page.preset ? page.preset.scope : "") + ", replacing what this layout held.",
                                    actionLabel: "Update",
                                    run: function () {
                                      if (page.preset && page.preset.scope === "all")
                                        Store.capture(page.name, "all");
                                      else
                                        Store.captureDesktop(page.name, page.preset ? page.preset.scope : "");
                                    }
                                  })
      }

      AButton {
        label: "Delete"
        danger: true
        enabled_: !Store.busy
        onClicked: Modals.confirm({
                                    title: "Delete \"" + page.name + "\"?",
                                    body: "Removes the saved layout file from the repo working tree. If it was committed, git still has it; if not, it is gone.",
                                    actionLabel: "Delete",
                                    danger: true,
                                    run: function () {
                                      Store.remove(page.name);
                                    }
                                  })
      }
    }

    Text {
      text: "Restoring a desktop-scoped layout brings its workspaces back to the desktop NUMBER it was saved from."
      color: Theme.disabledText
      font.pointSize: Theme.fontS
      width: col.width
      wrapMode: Text.Wrap
    }
  }
}
