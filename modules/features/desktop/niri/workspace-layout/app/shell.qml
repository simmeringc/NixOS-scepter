// The workspace layout manager, in the suite shape: sidebar of pages on the left,
// one page on the right, modal layer above both. The sidebar's pages are DYNAMIC —
// one entry per desktop, plus the saved layouts and, when any exist, the loose
// workspaces — so the map is never one long scroll: each desktop is its own page,
// and cross-desktop drags land on the sidebar entries themselves.
//
// Selection follows the session: when the active desktop changes (a chord, a
// switch from this window), the shown page snaps to it; picking a page by hand
// holds until the next external switch. The gold dot on an entry is "on screen",
// which is a different fact from "selected here".
//
// Everything shown comes from `wslayout show --json` and every action leaves
// through the wslayout CLI or the desktops plugin's IPC (Store.qml): the window is
// a view, never a second source of truth. Launch with `wslayout gui` (idempotent)
// or the desktop entry; QML edits go live on next launch, no rebuild.
import QtQuick
import Quickshell
import qs

ShellRoot {
  FloatingWindow {
    id: win
    title: "Workspace Layout"
    implicitWidth: 1240
    implicitHeight: 820
    minimumSize.width: 940
    minimumSize.height: 600
    color: Theme.bgDeep

    // Closing the window ends the process. Quickshell does NOT do this for you:
    // the instance keeps running with no window, and `wslayout gui` asks that
    // registry whether an app is open, so it would report "already running" and
    // raise nothing. The signal is `closed`; Qt.quit(), because QuickshellGlobal
    // has no quit method in 0.3.0 and the call fails silently in a handler.
    onClosed: Qt.quit()

    // The page roster, in sidebar order. Desktops lead; loose only exists while
    // niri holds workspaces outside the desktop system; layouts is always last.
    readonly property var pageKeys: {
      var keys = [];
      for (var i = 0; i < Store.desktops.length; i++)
        keys.push("desktop:" + Store.desktops[i].label);
      if (Store.loose.length > 0)
        keys.push("loose");
      keys.push("layouts");
      return keys;
    }

    function stepPage(delta) {
      const keys = pageKeys;
      var ix = keys.indexOf(Nav.current);
      if (ix === -1)
        ix = 0;
      ix = ((ix + delta) % keys.length + keys.length) % keys.length;
      Nav.current = keys[ix];
    }

    // Follow the session's active desktop; hand-picked pages hold until the next
    // external switch. Also the validity net: a page whose desktop vanished, or a
    // loose page with nothing loose, falls back to the active desktop.
    property string lastActive: ""

    Connections {
      target: Store

      function onModelChanged() {
        const act = Store.model && Store.model.activeDesktop ? String(Store.model.activeDesktop) : "";
        if (act !== "" && act !== win.lastActive) {
          win.lastActive = act;
          Nav.current = "desktop:" + act;
          return;
        }
        if (Nav.current === "" && act !== "") {
          Nav.current = "desktop:" + act;
          return;
        }
        if (Nav.current.indexOf("desktop:") === 0) {
          const l = Nav.current.slice(8);
          var found = false;
          for (var i = 0; i < Store.desktops.length; i++) {
            if (String(Store.desktops[i].label) === l)
              found = true;
          }
          if (!found)
            Nav.current = act !== "" ? "desktop:" + act : "layouts";
        } else if (Nav.current === "loose" && Store.loose.length === 0) {
          Nav.current = act !== "" ? "desktop:" + act : "layouts";
        }
      }
    }

    Item {
      id: keys
      anchors.fill: parent
      focus: true

      Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
          // Peel one modal at a time; only quit once nothing is open, so Escape
          // never closes the window out from under an explanation being read.
          if (Modals.open)
            Modals.pop();
          else
            Qt.quit();
          event.accepted = true;
          return;
        }
        if (Modals.open)
          return;
        if (event.key === Qt.Key_Q) {
          Qt.quit();
          event.accepted = true;
        } else if (event.key === Qt.Key_R && (event.modifiers & Qt.ControlModifier)) {
          Store.refresh();
          Store.refreshPresets();
          event.accepted = true;
        } else if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
          win.stepPage(1);
          event.accepted = true;
        } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
          win.stepPage(-1);
          event.accepted = true;
        } else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
          // Digits jump to page N, the suite contract — here that is the Nth
          // desktop's page. Switching the SESSION stays an explicit act on the
          // page, so a browse can never yank the screen.
          const n = event.key - Qt.Key_0;
          if (n <= Store.desktops.length) {
            Nav.current = "desktop:" + Store.desktops[n - 1].label;
            event.accepted = true;
          }
        }
      }

      Row {
        anchors.fill: parent

        // ---- sidebar ---------------------------------------------------------
        Rectangle {
          id: sidebar
          width: 210
          height: parent.height
          color: Theme.bgDeep

          Column {
            id: sidebarTop
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.padS
            spacing: 3

            Row {
              spacing: Theme.padS
              leftPadding: 4
              topPadding: 4

              Text {
                // fontM, not the page-title size: the name plus its two dots must
                // fit the 210px rail, and the pane title already carries the big
                // type.
                text: "Workspace Layout"
                color: Theme.text
                font.pointSize: Theme.fontM
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
              }

              StatusDot {
                state_: Store.worst()
                anchors.verticalCenter: parent.verticalCenter

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: Modals.info("health")
                }
              }

              InfoDot {
                topic: "app"
                size: 13
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Text {
              // Same order and wording as the footer of `wslayout show`.
              leftPadding: 4
              width: parent.width
              text: {
                var s = Store.stats;
                var d = s.desktops || 0;
                return d + (d === 1 ? " desktop · " : " desktops · ")
                  + s.lanes + (s.lanes === 1 ? " workspace" : " workspaces") + "\n"
                  + s.windows + (s.windows === 1 ? " window" : " windows")
                  + (s.parked > 0 ? " · " + s.parked + " off-screen" : "");
              }
              color: Theme.subtext
              font.pointSize: Theme.fontS
            }

            Item {
              width: 1
              height: Theme.padS
            }

            DeskGap {
              gapIndex: 1
              width: sidebarTop.width
            }

            Repeater {
              model: Store.desktops

              delegate: Column {
                id: entryWrap
                required property var modelData
                required property int index
                width: sidebarTop.width
                spacing: 3

                DeskEntry {
                  desk: entryWrap.modelData
                  width: entryWrap.width
                }

                DeskGap {
                  gapIndex: entryWrap.index + 2
                  width: entryWrap.width
                }
              }
            }

            NavRow {
              visible: Store.loose.length > 0
              label: "Not in a desktop"
              pageKey: "loose"
              width: sidebarTop.width
            }

            Item {
              width: 1
              height: Theme.padS
            }

            Rectangle {
              width: sidebarTop.width
              height: 1
              color: Theme.outline
              opacity: 0.5
            }

            Item {
              width: 1
              height: Theme.padS
            }

            NavRow {
              label: "Layouts"
              pageKey: "layouts"
              width: sidebarTop.width
            }
          }

          // The liveness footer, the suite shape: how fresh the picture is, then
          // the keys. No Refresh button — refresh is event-driven, and a control
          // that big for a fallback path read as a primary action.
          Column {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Theme.pad
            spacing: 3

            Text {
              width: parent.width
              visible: Store.busy || Store.notice !== ""
              text: Store.busy ? "working…" : Store.notice
              color: Store.busy ? Theme.accent : Theme.subtext
              font.pointSize: Theme.fontS
              elide: Text.ElideRight
            }

            Row {
              spacing: 6

              Rectangle {
                width: 7
                height: 7
                radius: 3.5
                color: Store.health("stream") === "ok" ? Theme.good : Theme.warn
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                text: Store.health("stream") === "ok" ? "live" : "polling — up to 10s behind"
                color: Theme.subtext
                font.pointSize: Theme.fontS
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Text {
              text: "1-9 pages · j/k step · Ctrl+R refresh · Esc close"
              color: Theme.disabledText
              font.pointSize: Theme.fontS - 1
              width: parent.width
              wrapMode: Text.Wrap
            }
          }
        }

        // ---- content ---------------------------------------------------------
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
              radius: Theme.radius - 4
              color: Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.14)

              Text {
                id: errText
                anchors.left: parent.left
                anchors.right: dismiss.left
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Theme.padS
                text: Store.lastError
                color: Theme.error
                font.pointSize: Theme.fontS
                wrapMode: Text.Wrap
              }

              Text {
                id: dismiss
                anchors.right: parent.right
                anchors.rightMargin: Theme.padS
                anchors.verticalCenter: parent.verticalCenter
                text: "dismiss"
                color: Theme.subtext
                font.pointSize: Theme.fontS

                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: Store.lastError = ""
                }
              }
            }

            Loader {
              id: pageLoader
              width: parent.width
              height: parent.height - (errBar.visible ? errBar.height + Theme.padS : 0)
              source: Nav.current === "layouts" ? "LayoutsPage.qml" : (Nav.current === "loose" ? "LoosePage.qml" : "DesktopPage.qml")

              onStatusChanged: {
                if (status === Loader.Error)
                  Store.lastError = "page failed to load: " + source;
              }
            }
          }
        }
      }
    }

    // Above everything, so an explanation opened from any row covers the whole
    // window rather than being clipped inside the panel it was opened from.
    ModalLayer {
      anchors.fill: parent
    }

    // The drag ghost: a small pill following the pointer with the name of what is
    // being carried. A drag cannot start while a modal is open, so the layers
    // never actually stack.
    Item {
      id: ghostLayer
      anchors.fill: parent
      visible: DragController.active
      z: 10

      Rectangle {
        x: DragController.x + 14
        y: DragController.y + 10
        implicitWidth: ghostText.implicitWidth + Theme.padS * 2
        implicitHeight: ghostText.implicitHeight + 8
        radius: Theme.radius
        color: Theme.card
        border.color: Theme.accent
        border.width: 1
        opacity: 0.92

        Text {
          id: ghostText
          anchors.centerIn: parent
          text: DragController.label
          color: Theme.text
          font.pointSize: Theme.fontS
          font.bold: true
        }
      }
    }

    Component.onCompleted: DragController.overlayItem = ghostLayer
  }

  // A plain page entry (loose, layouts): same selection language as the desktop
  // entries — accent edge bar and selection fill — minus their grip and drops.
  component NavRow: Rectangle {
    id: navRow
    property string label: ""
    property string pageKey: ""
    readonly property bool selected: Nav.current === pageKey

    height: 30
    radius: Theme.radius - 4
    color: selected ? Theme.selection : (navMouse.containsMouse ? Qt.rgba(Theme.card.r, Theme.card.g, Theme.card.b, 0.5) : "transparent")

    Rectangle {
      visible: navRow.selected
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      anchors.topMargin: 5
      anchors.bottomMargin: 5
      width: 3
      radius: 1.5
      color: Theme.accent
    }

    Text {
      anchors.left: parent.left
      anchors.leftMargin: 10
      anchors.verticalCenter: parent.verticalCenter
      text: navRow.label
      color: navRow.selected ? Theme.text : Theme.subtext
      font.pointSize: Theme.fontM
      font.bold: navRow.selected
    }

    MouseArea {
      id: navMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: Nav.current = navRow.pageKey
    }
  }
}
