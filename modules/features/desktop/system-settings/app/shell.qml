// System Settings: one window over the machine's control surfaces, in the suite shape:
// grouped sidebar of sections on the left, one page on the right, menu and modal
// layers above both, a drag ghost above those. Every fact shown comes from a domain
// CLI's JSON and every action leaves through the same CLI (the section stores);
// this file owns only navigation, keyboard, and the layer stack.
//
// Sections load lazily: a section's store starts on first navigation to it, and the
// Overview reads one cheap rollup instead, so an open window runs only the collectors
// for sections actually visited. Launch with `system-settings gui` (idempotent); QML
// edits go live on next launch, no rebuild.
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.devices
import qs.nixos
import qs.security
import qs.storage
import qs.workspaces

ShellRoot {
  FloatingWindow {
    id: win
    title: "System Settings"
    implicitWidth: 1320
    implicitHeight: 880
    minimumSize.width: 1100
    minimumSize.height: 700
    color: Theme.bgDeep

    // Closing the window ends the process. Quickshell does not do this for you: the
    // titlebar X leaves the instance running with no window, and `system-settings
    // gui` would then report "already running" and raise nothing, forever. The
    // signal is `closed`; closing does not clear `visible`.
    onClosed: Qt.quit()

    // The section registry, in sidebar order. The descriptor shape:
    //   key           the Nav prefix ("security"), also the barstate section key
    //   label         the sidebar section header
    //   dir           the page directory relative to this file ("security")
    //   pages         ordered list of { key, label, group? } — group starts a labeled
    //                 sub-header at the first page carrying a new value (the Device
    //                 Manager idiom)
    //   sidebarSource optional: a QML file in dir that renders the section's own
    //                 sidebar rows (the workspaces model); replaces the pages rows
    // A new section also touches three functions below in the same commit: the
    // startFor() and refreshCurrent() dispatches, and pageSource() when it owns keys
    // beyond its declared pages.
    readonly property var sections: [
      {
        key: "security",
        label: "Security",
        dir: "security",
        pages: [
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
      },
      {
        key: "storage",
        label: "Storage",
        dir: "storage",
        pages: [
          { key: "overview", label: "Overview" },
          { key: "pipeline", label: "Pipeline" },
          { key: "disks", label: "Disks" },
          { key: "vault", label: "Vault" },
          { key: "backups", label: "Backups" },
          { key: "snapshots", label: "Snapshots" },
          { key: "keys", label: "Keys" },
          { key: "tools", label: "Tools" }
        ]
      },
      {
        key: "nixos",
        label: "NixOS",
        dir: "nixos",
        pages: [
          { key: "overview", label: "Overview" },
          { key: "generations", label: "Generations" },
          { key: "store", label: "Store" },
          { key: "flake", label: "Flake" },
          { key: "search", label: "Search" }
        ]
      },
      {
        key: "devices",
        label: "Devices",
        dir: "devices",
        pages: [
          { key: "overview", label: "Overview" },
          { key: "layout", label: "Layout", group: "Video" },
          { key: "brightness", label: "Brightness", group: "Video" },
          { key: "color", label: "Color", group: "Video" },
          { key: "typography", label: "Typography", group: "Video" },
          { key: "streaming", label: "Streaming", group: "Video" },
          { key: "sound", label: "Output", group: "Audio" },
          { key: "microphone", label: "Input", group: "Audio" },
          { key: "bluetooth", label: "Devices", group: "Bluetooth" }
        ]
      },
      {
        key: "workspaces",
        label: "Workspaces",
        dir: "workspaces",
        pages: [{ key: "layouts", label: "Layouts" }],
        sidebarSource: "SidebarSection.qml"
      }
    ]

    property string lastError: ""

    // The ordered flat list of nav entries — Overview, then every declared page of
    // every section — used by j/k stepping and the digit jumps. Headers are not
    // entries. A section with sidebarSource contributes its declared pages only;
    // its dynamic keys are reachable by click and IPC, not by position.
    readonly property var navRows: {
      var rows = [{ key: "overview", label: "Overview" }];
      for (var i = 0; i < sections.length; i++) {
        var pages = sections[i].pages || [];
        for (var p = 0; p < pages.length; p++)
          rows.push({ key: sections[i].key + ":" + pages[p].key, label: pages[p].label });
      }
      return rows;
    }

    function stepPage(delta) {
      var rows = navRows;
      var ix = -1;
      for (var i = 0; i < rows.length; i++) {
        if (rows[i].key === Nav.current)
          ix = i;
      }
      if (ix === -1) {
        // A dynamic key (a workspaces desktop page) is not in the row list; step
        // relative to its section's nearest listed page instead of snapping to the
        // top of the whole app.
        var s = sectionOf(Nav.current);
        if (s !== null) {
          for (var j = 0; j < rows.length; j++) {
            if (rows[j].key.indexOf(s.key + ":") === 0)
              ix = j;
          }
        }
      }
      if (ix === -1)
        ix = 0;
      ix = ((ix + delta) % rows.length + rows.length) % rows.length;
      Nav.current = rows[ix].key;
    }

    function jumpPage(n) {
      var rows = navRows;
      if (n >= 1 && n <= rows.length)
        Nav.current = rows[n - 1].key;
    }

    // The registry entry owning a qualified key, or null: "overview" and unknown
    // prefixes both resolve to null and fall back to the Overview.
    function sectionOf(key) {
      var ix = key.indexOf(":");
      if (ix <= 0)
        return null;
      var sk = key.slice(0, ix);
      for (var i = 0; i < sections.length; i++) {
        if (sections[i].key === sk)
          return sections[i];
      }
      return null;
    }

    // Key to page file. The convention: dir, then the page key with its first letter
    // upcased, then "Page.qml". A section owning keys beyond its declared pages (the
    // workspaces "desktop:3" form) will add a per-section prefix map here — prefix to
    // page file, consulted before the convention; only the registry lookup exists
    // today. No side effects in here: it runs inside the Loader's binding.
    function pageSource(key) {
      var s = sectionOf(key);
      if (s === null)
        return "OverviewPage.qml";
      var rest = key.slice(String(s.key).length + 1);
      // The workspaces section owns keys beyond its declared pages; the prefixed
      // forms carry a payload after the colon and cannot use the filename
      // convention. The unprefixed ones (layouts, loose) fall through to it.
      if (s.key === "workspaces") {
        if (rest.indexOf("desktop:") === 0)
          return "workspaces/DesktopPage.qml";
        if (rest.indexOf("recovery:") === 0)
          return "workspaces/RecoveryPage.qml";
        if (rest.indexOf("layout:") === 0)
          return "workspaces/LayoutDetailPage.qml";
      }
      return s.dir + "/" + rest.charAt(0).toUpperCase() + rest.slice(1) + "Page.qml";
    }

    // Lazy store start, called on every navigation and once at startup. Only the
    // overview store exists today; a migrated section's descriptor names its hook in
    // storeStart and this function learns to dispatch it in the same commit.
    function startFor(key) {
      var s = sectionOf(key);
      if (s === null) {
        OverviewStore.start();
        if (key !== "overview" && key !== "")
          lastError = "Section not built yet: " + key + " — showing Overview";
        return;
      }
      if (s.key === "nixos")
        NixosStore.start();
      else if (s.key === "storage")
        StorageStore.start();
      else if (s.key === "security")
        SecurityStore.start();
      else if (s.key === "workspaces")
        WorkspaceStore.start();
      else if (s.key === "devices")
        DeviceStore.start();
    }

    // Ctrl+R refreshes whatever owns the current page. Sections add their stores to
    // this dispatch as they land.
    function refreshCurrent() {
      var s = sectionOf(Nav.current);
      if (s === null) {
        OverviewStore.refresh();
        return;
      }
      if (s.key === "nixos")
        NixosStore.refresh();
      else if (s.key === "storage")
        StorageStore.refresh();
      else if (s.key === "security")
        SecurityStore.refresh();
      else if (s.key === "workspaces") {
        WorkspaceStore.refresh();
        WorkspaceStore.refreshPresets();
      } else if (s.key === "devices")
        DeviceStore.refresh();
    }

    // Section store failures land in the window's one error bar; each migrated
    // section adds its store here.
    Connections {
      target: NixosStore

      function onLastErrorChanged() {
        if (NixosStore.lastError !== "")
          win.lastError = NixosStore.lastError;
      }
    }

    Connections {
      target: StorageStore

      function onLastErrorChanged() {
        if (StorageStore.lastError !== "")
          win.lastError = StorageStore.lastError;
      }
    }

    Connections {
      target: SecurityStore

      function onLastErrorChanged() {
        if (SecurityStore.lastError !== "")
          win.lastError = SecurityStore.lastError;
      }
    }

    Connections {
      target: WorkspaceStore

      function onLastErrorChanged() {
        if (WorkspaceStore.lastError !== "")
          win.lastError = WorkspaceStore.lastError;
      }
    }

    Connections {
      target: DeviceStore

      function onLastErrorChanged() {
        if (DeviceStore.lastError !== "")
          win.lastError = DeviceStore.lastError;
      }
    }

    Connections {
      target: Nav

      function onCurrentChanged() {
        win.startFor(Nav.current);
      }
    }

    // `system-settings gui <section>` lands on a section in a running instance.
    IpcHandler {
      target: "nav"

      function open(key: string): string {
        var k = String(key);
        if (k === "overview" || win.sectionOf(k) !== null) {
          Nav.current = k;
          return "ok";
        }
        return "unknown";
      }
    }

    Item {
      id: keys
      anchors.fill: parent
      focus: true

      Keys.onPressed: event => {
        // The menu is the outermost transient: Escape peels it first, and every
        // other key waits until it is gone, same contract as the modal stack.
        if (Menus.open) {
          if (event.key === Qt.Key_Escape) {
            Menus.close();
            event.accepted = true;
          }
          return;
        }
        if (event.key === Qt.Key_R && (event.modifiers & Qt.ControlModifier)) {
          win.refreshCurrent();
          event.accepted = true;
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
          return; // navigation belongs to the page underneath, not the dialog
        if (event.key === Qt.Key_Q) {
          Qt.quit();
          event.accepted = true;
        } else if (event.key === Qt.Key_J || event.key === Qt.Key_Down) {
          win.stepPage(1);
          event.accepted = true;
        } else if (event.key === Qt.Key_K || event.key === Qt.Key_Up) {
          win.stepPage(-1);
          event.accepted = true;
        } else if ((event.key >= Qt.Key_1 && event.key <= Qt.Key_9) || event.key === Qt.Key_0) {
          // Digits address the flat row list positionally, 0 the tenth, whatever it
          // currently contains.
          win.jumpPage(event.key === Qt.Key_0 ? 10 : event.key - Qt.Key_0);
          event.accepted = true;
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

          // Anchored rather than a free Row so the health dot can never be pushed
          // off the 210px rail by a wide font: the wordmark elides instead.
          Item {
            id: brand
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Theme.pad
            height: brandText.implicitHeight + Theme.padS

            SettingsMark {
              id: brandMark
              size: 20
              anchors.left: parent.left
              anchors.verticalCenter: parent.verticalCenter
            }

            Text {
              id: brandText
              anchors.left: brandMark.right
              anchors.leftMargin: Theme.padS
              anchors.right: brandDot.left
              anchors.rightMargin: Theme.padS
              anchors.verticalCenter: parent.verticalCenter
              text: "System Settings"
              color: Theme.text
              font.pointSize: Theme.fontXL
              font.bold: true
              elide: Text.ElideRight
            }

            // Worst-of across every section, from the same rollup the bar's gear
            // reads. Off until the overview store has started: never a false green.
            StatusDot {
              id: brandDot
              state_: OverviewStore.started && OverviewStore.bar && OverviewStore.bar.state ? String(OverviewStore.bar.state) : "off"
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter

              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: Modals.info("overview.health")
              }
            }
          }

          Flickable {
            id: navFlick
            anchors.top: brand.bottom
            anchors.bottom: footer.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: Theme.padS
            anchors.topMargin: Theme.pad
            clip: true
            contentHeight: navCol.implicitHeight + Theme.padS
            boundsBehavior: Flickable.StopAtBounds
            // Frozen during a drag: the rail must never steal the grab from a grip
            // (preventStealing on the handles is the other half of that contract).
            interactive: !DragController.active

            // The rail is taller than the window, so a drag aimed at an entry below
            // the fold needs the rail to move under the captured pointer: hovering
            // the rail's top or bottom edge mid-drag scrolls it.
            Timer {
              interval: 16
              repeat: true
              running: DragController.active
              onTriggered: {
                if (DragController.x > sidebar.width + 20)
                  return;
                var topY = navFlick.mapToItem(null, 0, 0).y;
                var zone = 36;
                var maxY = Math.max(0, navFlick.contentHeight - navFlick.height);
                if (DragController.y < topY + zone)
                  navFlick.contentY = Math.max(0, navFlick.contentY - 8);
                else if (DragController.y > topY + navFlick.height - zone)
                  navFlick.contentY = Math.min(maxY, navFlick.contentY + 8);
              }
            }

            Column {
              id: navCol
              anchors.left: parent.left
              anchors.right: parent.right
              spacing: 2

              NavRow {
                label: "Overview"
                pageKey: "overview"
                width: navCol.width
              }

              Repeater {
                model: win.sections

                delegate: Column {
                  id: secCol
                  required property var modelData
                  width: navCol.width
                  spacing: 2

                  SectionLabel {
                    text: String(secCol.modelData.label || secCol.modelData.key)
                  }

                  // A section that renders its own sidebar rows (dynamic entries,
                  // drop targets) loads them here in place of the declared pages.
                  Loader {
                    visible: secCol.modelData.sidebarSource !== undefined
                    active: secCol.modelData.sidebarSource !== undefined
                    width: parent.width
                    source: active ? secCol.modelData.dir + "/" + secCol.modelData.sidebarSource : ""
                    onStatusChanged: {
                      if (status === Loader.Error)
                        win.lastError = "Sidebar failed to load: " + source;
                    }
                  }

                  Repeater {
                    model: secCol.modelData.sidebarSource !== undefined ? [] : (secCol.modelData.pages || [])

                    delegate: Column {
                      id: pageEntry
                      required property var modelData
                      required property int index
                      readonly property var pages: secCol.modelData.pages || []
                      readonly property bool startsGroup: modelData.group !== undefined && modelData.group !== "" && (index === 0 || pages[index - 1].group !== modelData.group)
                      width: navCol.width
                      spacing: 0

                      GroupLabel {
                        visible: pageEntry.startsGroup
                        text: pageEntry.startsGroup ? String(pageEntry.modelData.group) : ""
                      }

                      NavRow {
                        label: String(pageEntry.modelData.label)
                        pageKey: secCol.modelData.key + ":" + pageEntry.modelData.key
                        width: pageEntry.width
                      }
                    }
                  }
                }
              }
            }
          }

          // The liveness footer, the suite shape: how fresh the rollup is, then the
          // keys. No Refresh button — Ctrl+R is the manual override.
          Column {
            id: footer
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Theme.pad
            spacing: 3

            Row {
              spacing: 6

              Rectangle {
                width: 7
                height: 7
                radius: 3.5
                color: !OverviewStore.started ? Theme.off : OverviewStore.stale ? Theme.warn : Theme.good
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                // Names the ROLLUP deliberately: sections have their own event-driven
                // freshness, and this row only describes the dot beside it.
                text: !OverviewStore.started ? "rollup idle" : OverviewStore.stale ? "rollup stale — not answering" : "rollup: up to 30s behind"
                color: Theme.subtext
                font.pointSize: Theme.fontS
                anchors.verticalCenter: parent.verticalCenter
              }

              InfoDot {
                topic: "overview.health"
                size: 13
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
              visible: win.lastError !== ""
              radius: Theme.radius - 4
              color: Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.14)

              Text {
                id: errText
                anchors.left: parent.left
                anchors.right: dismiss.left
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Theme.padS
                text: win.lastError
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
                  onClicked: win.lastError = ""
                }
              }
            }

            Loader {
              id: pageLoader
              width: parent.width
              height: parent.height - (errBar.visible ? errBar.height + Theme.padS : 0)
              source: win.pageSource(Nav.current)

              onStatusChanged: {
                if (status === Loader.Error)
                  win.lastError = "Page failed to load: " + source;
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

    // Above everything interactive, so an explanation opened from any row covers the
    // whole window rather than being clipped inside the panel it was opened from.
    ModalLayer {
      anchors.fill: parent
      z: 6
      keyboardOwner: keys
    }

    // The drag ghost: a small pill following the pointer with the name of what is
    // being carried. A drag cannot start while a modal is open, so the layers never
    // actually stack.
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

    Component.onCompleted: {
      DragController.overlayItem = ghostLayer;
      startFor(Nav.current);
    }
  }

  // A sidebar section heading: quiet, structural. More air above than below, so the
  // label binds to the rows that follow it.
  component SectionLabel: Text {
    leftPadding: 6
    topPadding: Theme.padS + 2
    bottomPadding: 2
    font.pointSize: Theme.fontS
    font.capitalization: Font.AllUppercase
    font.letterSpacing: 1.2
    color: Theme.subtext
  }

  // A sub-group heading within a section, one step quieter than the section header.
  component GroupLabel: Text {
    leftPadding: 6
    topPadding: 5
    bottomPadding: 2
    font.pointSize: Theme.fontS - 1
    font.capitalization: Font.AllUppercase
    font.letterSpacing: 1
    color: Theme.off
  }

  // One nav entry: selection fill with accent text, hover lift, and the accent edge
  // bar the whole suite uses for the current page.
  component NavRow: Rectangle {
    id: navRow
    property string label: ""
    property string pageKey: ""
    readonly property bool selected: Nav.current === pageKey

    height: 30
    radius: Theme.radius - 4
    color: selected ? Theme.selection : (navMouse.containsMouse ? Theme.cardHi : "transparent")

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
      anchors.right: parent.right
      anchors.rightMargin: 6
      anchors.verticalCenter: parent.verticalCenter
      text: navRow.label
      color: navRow.selected ? Theme.accent : Theme.subtext
      font.pointSize: Theme.fontM
      font.bold: navRow.selected
      elide: Text.ElideRight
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
