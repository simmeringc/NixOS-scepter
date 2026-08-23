// The workspace layout manager, in the suite shape: sidebar of pages on the left,
// one page on the right, modal layer above both. The sidebar's pages are DYNAMIC —
// one entry per workspace, plus the saved layouts and, when any exist, the loose
// lanes — so the map is never one long scroll: each workspace is its own page,
// and cross-desktop drags land on the sidebar entries themselves.
//
// Selection follows the session: when the active workspace changes (a chord, a
// switch from this window), the shown page snaps to it; picking a page by hand
// holds until the next external switch. The gold dot on an entry is "on screen",
// which is a different fact from "selected here".
//
// Everything shown comes from `wslayout show --json` and every action leaves
// through the wslayout CLI or the workspaces plugin's IPC (Store.qml): the window is
// a view, never a second source of truth. Launch with `wslayout gui` (idempotent)
// or the workspace entry; QML edits go live on next launch, no rebuild.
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

    // The page roster, in sidebar order: the workspaces section (entries, then the
    // loose page while any exist), then the layouts section (the save-and-manage
    // hub, then one page per saved layout).
    // Page keys reuse the plugin's own qualified-label form: "desktop:2" is the
    // primary set, "desktop:2@DP-2" another display's, so one parse rule covers
    // both everywhere a key is read.
    readonly property var pageKeys: {
      var keys = [];
      const sets = Store.sets.length > 0 ? Store.sets : [{
          "key": "",
          "desktops": Store.desktops
        }];
      for (var s = 0; s < sets.length; s++) {
        const sk = String(sets[s].key || "");
        const dl = sets[s].desktops || [];
        for (var i = 0; i < dl.length; i++)
          keys.push("desktop:" + dl[i].label + (sk !== "" ? "@" + sk : ""));
      }
      for (var r = 0; r < Store.recovery.length; r++)
        keys.push("recovery:" + Store.recovery[r].recKey);
      if (Store.loose.length > 0)
        keys.push("loose");
      keys.push("layouts");
      for (var p = 0; p < Store.presets.length; p++)
        keys.push("layout:" + Store.presets[p].preset);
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

    // Follow the session's active workspace; hand-picked pages hold until the next
    // external switch. Also the validity net: a page whose workspace vanished, or a
    // loose page with nothing loose, falls back to the active workspace.
    property string lastActive: ""

    Connections {
      target: Store

      function onModelChanged() {
        // Follow the set holding the keyboard: its active workspace's page,
        // qualified when the keyboard is on another display's set.
        const fSet = Store.setOf(Store.focusedSet);
        const fAct = fSet !== null && fSet.activeDesktop ? String(fSet.activeDesktop) : (Store.model && Store.model.activeDesktop ? String(Store.model.activeDesktop) : "");
        const fSuffix = Store.focusedSet !== "" ? "@" + Store.focusedSet : "";
        const act = fAct !== "" ? fAct + fSuffix : "";
        // A create dispatched from here selects its newborn page the moment the
        // model shows more workspaces than existed at dispatch.
        if (Store.selectNewestOver >= 0 && Store.desktops.length > Store.selectNewestOver) {
          Store.selectNewestOver = -1;
          if (act !== "")
            win.lastActive = act; // the create did not switch; do not double-fire the follow
          Nav.current = "desktop:" + Store.desktops[Store.desktops.length - 1].label;
          return;
        }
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
          if (win.pageKeys.indexOf(Nav.current) === -1)
            Nav.current = act !== "" ? "desktop:" + act : "layouts";
        } else if (Nav.current.indexOf("recovery:") === 0) {
          if (win.pageKeys.indexOf(Nav.current) === -1)
            Nav.current = act !== "" ? "desktop:" + act : "layouts";
        } else if (Nav.current === "loose" && Store.loose.length === 0) {
          Nav.current = act !== "" ? "desktop:" + act : "layouts";
        }
      }

      function onPresetsChanged() {
        // A layout page whose file was deleted falls back to the hub.
        if (Nav.current.indexOf("layout:") === 0) {
          const n = Nav.current.slice(7);
          var ok = false;
          for (var i = 0; i < Store.presets.length; i++) {
            if (String(Store.presets[i].preset) === n)
              ok = true;
          }
          if (!ok)
            Nav.current = "layouts";
        }
      }
    }

    Item {
      id: keys
      anchors.fill: parent
      focus: true

      Keys.onPressed: event => {
        // The menu is the outermost transient: Escape peels it first, and other
        // keys wait until it is gone, same contract as the modal stack below.
        if (Menus.open) {
          if (event.key === Qt.Key_Escape) {
            Menus.close();
            event.accepted = true;
          }
          return;
        }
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
        } else if ((event.key >= Qt.Key_1 && event.key <= Qt.Key_9) || event.key === Qt.Key_0) {
          // Digits jump to page N, the suite contract — here that is the Nth
          // workspace's page, with 0 the tenth to match the global chords.
          // Switching the SESSION stays an explicit act on the page, so a browse
          // can never yank the screen.
          const n = event.key === Qt.Key_0 ? 10 : event.key - Qt.Key_0;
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
                return d + (d === 1 ? " workspace · " : " workspaces · ")
                  + s.lanes + (s.lanes === 1 ? " lane" : " lanes") + "\n"
                  + s.windows + (s.windows === 1 ? " window" : " windows")
                  + (s.parked > 0 ? " · " + s.parked + " off-screen" : "")
                  + ((s.sets || 1) > 1 ? " · " + s.sets + " displays" : "");
              }
              color: Theme.subtext
              font.pointSize: Theme.fontS
            }

            Item {
              width: 1
              height: Theme.padS
            }

            // One section per display's set, primary first. With a single set the
            // heading stays the plain "Workspaces" and the rail is pixel-identical
            // to the one-set era; a second display gives every section its device
            // name.
            Repeater {
              model: Store.sets.length > 0 ? Store.sets : [{
                  "key": "",
                  "device": "",
                  "desktops": Store.desktops
                }]

              delegate: Column {
                id: setSection

                required property var modelData
                required property int index

                readonly property string setKey: String(modelData.key || "")
                width: sidebarTop.width
                spacing: 3

                SectionLabel {
                  text: Store.sets.length > 1 ? String(setSection.modelData.device || setSection.modelData.output || "Workspaces") : "Workspaces"
                }

                DeskGap {
                  gapIndex: 1
                  setKey: setSection.setKey
                  width: setSection.width
                }

                Repeater {
                  model: setSection.modelData.desktops || []

                  delegate: Column {
                    id: entryWrap
                    required property var modelData
                    required property int index
                    width: setSection.width
                    spacing: 3

                    DeskEntry {
                      desk: entryWrap.modelData
                      setKey: setSection.setKey
                      width: entryWrap.width
                    }

                    DeskGap {
                      gapIndex: entryWrap.index + 2
                      setKey: setSection.setKey
                      width: entryWrap.width
                    }
                  }
                }

                NewDesktopRow {
                  setKey: setSection.setKey
                  deskCount: (setSection.modelData.desktops || []).length
                  width: setSection.width
                }
              }
            }

            // The recovery area: offline displays whose workspace sets are waiting.
            // Absent while nothing waits — a section for an empty state is a dead
            // control.
            SectionLabel {
              visible: Store.recovery.length > 0
              text: "Recovery"
            }

            Repeater {
              model: Store.recovery

              delegate: NavRow {
                required property var modelData
                label: String(modelData.device || modelData.fromKey) + " · " + (modelData.workspaces || []).length
                pageKey: "recovery:" + modelData.recKey
                width: sidebarTop.width
              }
            }

            NavRow {
              visible: Store.loose.length > 0
              label: "Not in a workspace"
              pageKey: "loose"
              width: sidebarTop.width
            }

            Item {
              width: 1
              height: Theme.pad
            }

            SectionLabel {
              text: "Layouts"
            }

            NavRow {
              label: "Save & manage"
              pageKey: "layouts"
              width: sidebarTop.width
            }

            Repeater {
              model: Store.presets

              delegate: LayoutEntry {
                required property var modelData
                preset: modelData
                width: sidebarTop.width
              }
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
              text: "1-9,0 pages · j/k step · Ctrl+R refresh · Esc close"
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
              source: Nav.current === "layouts" ? "LayoutsPage.qml" : (Nav.current === "loose" ? "LoosePage.qml" : (Nav.current.indexOf("layout:") === 0 ? "LayoutDetailPage.qml" : (Nav.current.indexOf("recovery:") === 0 ? "RecoveryPage.qml" : "DesktopPage.qml")))

              onStatusChanged: {
                if (status === Loader.Error)
                  Store.lastError = "page failed to load: " + source;
              }
            }
          }
        }
      }
    }

    // The one open menu, above the content and below the modal layer: a menu row
    // that needs a consequence gate opens a confirm on top of itself.
    MenuLayer {
      anchors.fill: parent
      z: 5
    }

    // Above everything, so an explanation opened from any row covers the whole
    // window rather than being clipped inside the panel it was opened from.
    ModalLayer {
      anchors.fill: parent
      z: 6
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

  // A sidebar section heading: small caps, quiet, structure not content. The
  // asymmetric padding is the section rhythm — more air above than below, so the
  // label binds to what follows it.
  component SectionLabel: Text {
    leftPadding: 6
    topPadding: 4
    bottomPadding: 2
    font.pointSize: Theme.fontS - 1
    font.capitalization: Font.AllUppercase
    font.letterSpacing: 1.2
    color: Theme.disabledText
  }

  // "+ New workspace": click creates one in the background and this window shows its
  // page; dropping a window or a lane on it creates the workspace seeded with
  // what was dropped. The session never switches — creating while organizing is
  // not a request to go there.
  component NewDesktopRow: Rectangle {
    id: newRow
    // Which display's set this row creates in ("" = primary) and that set's own
    // count: the ten-workspace ceiling is PER DISPLAY, matching the digit chords
    // each display's keyboard reaches.
    property string setKey: ""
    property int deskCount: Store.desktops.length
    // At ten workspaces the row stops pretending: the digit chords end at Mod+Alt+0,
    // so the plugin refuses an eleventh — this says so BEFORE the click instead of
    // after it.
    readonly property bool atCap: deskCount >= 10
    height: 30
    radius: Theme.radius - 4
    color: newDrop.containsDrag ? Theme.selection : (newMouse.containsMouse && !atCap ? Qt.rgba(Theme.card.r, Theme.card.g, Theme.card.b, 0.5) : "transparent")
    border.color: newDrop.containsDrag ? Theme.accent : "transparent"
    border.width: newDrop.containsDrag ? 1 : 0

    Text {
      anchors.left: parent.left
      anchors.leftMargin: 10
      anchors.right: parent.right
      anchors.rightMargin: 8
      anchors.verticalCenter: parent.verticalCenter
      text: newRow.atCap ? "+ New workspace — ten is the ceiling" : (newDrop.containsDrag ? (DragController.kind === "window" ? "+ new workspace for this window" : "+ new workspace from this lane") : "+ New workspace")
      color: newRow.atCap ? Theme.disabledText : (newDrop.containsDrag ? Theme.accent : (newMouse.containsMouse ? Theme.text : Theme.subtext))
      font.pointSize: newRow.atCap ? Theme.fontS : Theme.fontM
      elide: Text.ElideRight
    }

    MouseArea {
      id: newMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: newRow.atCap ? Qt.ArrowCursor : Qt.PointingHandCursor
      onClicked: {
        if (newRow.atCap) {
          Modals.push({
                        "kind": "info-inline",
                        "title": "Ten workspaces is the ceiling",
                        "body": "The digit chords address workspaces positionally per display and end at Mod+Alt+0, so an eleventh workspace would be one no key can reach. Close a workspace to make room."
                      });
          return;
        }
        if (!Store.busy)
          Store.createDesktop("", "", "Workspace created — it is the last entry in its section", newRow.setKey);
      }
    }

    DropArea {
      id: newDrop
      anchors.fill: parent
      keys: ["window", "lane"]
      enabled: !Store.busy && !newRow.atCap

      onDropped: {
        const p = DragController.payload;
        if (DragController.kind === "window" && p && p.id !== undefined && p.id !== -1)
          Store.createDesktop("window", p.id, "New workspace created for " + (p.app || "the window"), newRow.setKey);
        else if (DragController.kind === "lane" && p && p.name)
          // Raw name: the CLI wrapper URI-encodes exactly once.
          Store.createDesktop("lane", String(p.name), "New workspace created from the lane", newRow.setKey);
      }
    }
  }

  // One saved layout in the sidebar: click opens its page. The quiet count keeps
  // the list scannable without reading names twice.
  component LayoutEntry: Rectangle {
    id: layoutRow
    property var preset: ({})
    readonly property string name: preset && preset.preset ? String(preset.preset) : ""
    readonly property bool selected: Nav.current === "layout:" + name

    height: 30 // the one sidebar row height
    radius: Theme.radius - 4
    color: selected ? Theme.selection : (layoutMouse.containsMouse ? Qt.rgba(Theme.card.r, Theme.card.g, Theme.card.b, 0.5) : "transparent")

    Rectangle {
      visible: layoutRow.selected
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
      anchors.right: layoutCount.left
      anchors.rightMargin: 6
      anchors.verticalCenter: parent.verticalCenter
      text: layoutRow.name
      color: layoutRow.selected ? Theme.text : Theme.subtext
      font.pointSize: Theme.fontM
      font.bold: layoutRow.selected
      elide: Text.ElideRight
    }

    Text {
      id: layoutCount
      anchors.right: parent.right
      anchors.rightMargin: 8
      anchors.verticalCenter: parent.verticalCenter
      text: layoutRow.preset && layoutRow.preset.windows !== undefined ? String(layoutRow.preset.windows) : ""
      color: Theme.disabledText
      font.pointSize: Theme.fontS - 1
    }

    MouseArea {
      id: layoutMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: Nav.current = "layout:" + layoutRow.name
    }
  }

  // A plain page entry (loose, layouts): same selection language as the workspace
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
