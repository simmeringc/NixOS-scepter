// System Settings: one window over the machine's control surfaces, in three panes:
// an icon rail of sections on the far left, the selected section's page column
// beside it, one page on the right, menu and modal layers above all three, a drag
// ghost above those. Every fact shown comes from a domain CLI's JSON and every
// action leaves through the same CLI (the section stores); this file owns only
// navigation, search, keyboard, and the layer stack.
//
// Sections load lazily: a section's store starts on first navigation to it. The
// rail's per-section health dots need the cheap rollup at all times, so the
// overview store starts with the window — one CLI read per 30s — while the five
// section stores keep the visit-to-start contract. Launch with `system-settings
// gui` (idempotent); QML edits go live on next launch, no rebuild.
import QtQuick
import QtQuick.Controls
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

    // The section registry, in rail order. Sections no longer feed one global flat
    // list: each section's declared pages fill the page column and the j/k and
    // digit keys while that section is selected, and the rail steps between
    // sections. The descriptor shape:
    //   key           the Nav prefix ("security"), also the barstate section key
    //   label         the page column header (and the rail label unless railLabel
    //                 overrides it with something short enough for the 68px button)
    //   dir           the page directory relative to this file ("security")
    //   pages         ordered list of { key, label, group? } — group starts a labeled
    //                 sub-header at the first page carrying a new value (the Device
    //                 Manager idiom)
    //   sidebarSource optional: a QML file in dir that renders the section's own
    //                 page column rows (the workspaces model); replaces the pages rows
    // A new section also touches three functions below in the same commit: the
    // startFor() and refreshCurrent() dispatches, and pageSource() when it owns keys
    // beyond its declared pages — plus a glyph kind in SectionGlyph.qml.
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
        railLabel: "Spaces",
        dir: "workspaces",
        pages: [{ key: "layouts", label: "Layouts" }],
        sidebarSource: "SidebarSection.qml"
      }
    ]

    property string lastError: ""

    // The registry entry the current page belongs to; null on the Overview (and on
    // any unknown key, which startFor reports and the Loader falls back from).
    readonly property var currentSection: sectionOf(Nav.current)

    // Where each section was last, this session: rail clicks and bracket steps
    // return to the page you left, not the section's first page. Keyed by section
    // key, written by the Nav connection below, never persisted.
    property var lastVisited: ({})

    readonly property bool searching: searchField.text !== ""

    // Global search: every declared page of every section whose label, section
    // label, or page key contains the query, case-insensitive. Dynamic workspaces
    // pages are not in here — they are a session model, not a settings roster.
    readonly property var searchResults: {
      var q = searchField.text.trim().toLowerCase();
      if (q === "")
        return [];
      var out = [];
      for (var i = 0; i < sections.length; i++) {
        var s = sections[i];
        var slab = String(s.label).toLowerCase();
        var pages = s.pages || [];
        for (var p = 0; p < pages.length; p++) {
          var pg = pages[p];
          if (String(pg.label).toLowerCase().indexOf(q) !== -1 || slab.indexOf(q) !== -1 || String(pg.key).toLowerCase().indexOf(q) !== -1)
            out.push({ key: s.key + ":" + pg.key, label: String(pg.label), section: String(s.label) });
        }
      }
      return out;
    }

    // The keyboard cursor within the search results; reset on every edit.
    property int searchHi: 0

    function openSearchResult(ix) {
      var rs = searchResults;
      if (rs.length === 0)
        return;
      var i = Math.max(0, Math.min(ix, rs.length - 1));
      Nav.current = rs[i].key;
      searchField.text = "";
      keys.forceActiveFocus();
    }

    // The current section's page keys, qualified, in column order: what j/k and the
    // digits address. Empty on the Overview — one page needs no stepping. The
    // workspaces section steps across its full dynamic roster (desktops, recovery,
    // loose, layouts) so every visible row is reachable by key.
    function sectionPageKeys(navKey) {
      var s = sectionOf(navKey);
      if (s === null)
        return [];
      if (s.key === "workspaces") {
        var dyn = WorkspacesNav.pageKeys || [];
        var out = [];
        for (var i = 0; i < dyn.length; i++)
          out.push("workspaces:" + dyn[i]);
        return out;
      }
      var pages = s.pages || [];
      var qual = [];
      for (var p = 0; p < pages.length; p++)
        qual.push(s.key + ":" + pages[p].key);
      return qual;
    }

    function stepPage(delta) {
      var rows = sectionPageKeys(Nav.current);
      if (rows.length === 0)
        return;
      var ix = rows.indexOf(Nav.current);
      if (ix === -1) {
        // The current key fell out of the roster (a workspaces page whose subject
        // vanished mid-step): land on the section's first row rather than nowhere.
        Nav.current = rows[0];
        return;
      }
      ix = ((ix + delta) % rows.length + rows.length) % rows.length;
      Nav.current = rows[ix];
    }

    function jumpPage(n) {
      var rows = sectionPageKeys(Nav.current);
      if (n >= 1 && n <= rows.length)
        Nav.current = rows[n - 1];
    }

    // Rail-order stepping: Overview, then every section, wrapping. Lands on the
    // section's last-visited page, same as a rail click.
    function stepSection(delta) {
      var order = ["overview"];
      for (var i = 0; i < sections.length; i++)
        order.push(sections[i].key);
      var cur = currentSection === null ? "overview" : currentSection.key;
      var ix = order.indexOf(cur);
      if (ix === -1)
        ix = 0;
      ix = ((ix + delta) % order.length + order.length) % order.length;
      openSection(order[ix]);
    }

    // What a rail click does: the section's last-visited page this session, falling
    // back to its first declared page ("workspaces:layouts" for the workspaces
    // section, whose column renders more than its declared roster).
    function openSection(sk) {
      if (sk === "overview") {
        Nav.current = "overview";
        return;
      }
      var lv = lastVisited[sk];
      if (lv !== undefined && lv !== "") {
        Nav.current = lv;
        return;
      }
      if (sk === "workspaces") {
        Nav.current = "workspaces:layouts";
        return;
      }
      for (var i = 0; i < sections.length; i++) {
        if (sections[i].key === sk) {
          Nav.current = sk + ":" + sections[i].pages[0].key;
          return;
        }
      }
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
        // Remember where each section was left, for rail clicks and bracket steps.
        // Rebuilt rather than mutated: the reassign-not-mutate house rule.
        var s = win.sectionOf(Nav.current);
        if (s !== null) {
          var nm = {};
          for (var k in win.lastVisited)
            nm[k] = win.lastVisited[k];
          nm[s.key] = Nav.current;
          win.lastVisited = nm;
        }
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
        } else if (event.key === Qt.Key_BracketLeft) {
          win.stepSection(-1);
          event.accepted = true;
        } else if (event.key === Qt.Key_BracketRight) {
          win.stepSection(1);
          event.accepted = true;
        } else if (event.key === Qt.Key_Slash && event.modifiers === Qt.NoModifier) {
          searchField.forceActiveFocus();
          searchField.selectAll();
          event.accepted = true;
        } else if ((event.key >= Qt.Key_1 && event.key <= Qt.Key_9) || event.key === Qt.Key_0) {
          // Digits address the current section's page rows positionally, 0 the
          // tenth, whatever the roster currently contains.
          win.jumpPage(event.key === Qt.Key_0 ? 10 : event.key - Qt.Key_0);
          event.accepted = true;
        }
      }

      Row {
        anchors.fill: parent

        // ---- rail ------------------------------------------------------------
        // One button per section, Overview first. Disabled while a drag is in
        // flight: a drag can only start from the workspaces column, which is
        // already shown, and switching sections mid-drag would destroy the drop
        // targets under the pointer.
        Rectangle {
          id: rail
          width: 76
          height: parent.height
          color: Theme.bgDeep

          SettingsMark {
            id: railMark
            size: 22
            anchors.top: parent.top
            anchors.topMargin: Theme.pad
            anchors.horizontalCenter: parent.horizontalCenter

            MouseArea {
              anchors.fill: parent
              enabled: !DragController.active
              cursorShape: Qt.PointingHandCursor
              onClicked: Nav.current = "overview"
            }
          }

          Column {
            anchors.top: railMark.bottom
            anchors.topMargin: Theme.pad
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 6

            RailButton {
              glyphKind: "overview"
              label: "Overview"
              selected: win.currentSection === null
              // The worst-of dot the old brand row carried, now on the Overview's
              // own button; warn/bad only, like every rail dot.
              phase: OverviewStore.bar && OverviewStore.bar.state ? String(OverviewStore.bar.state) : ""
              onActivated: win.openSection("overview")
            }

            Repeater {
              model: win.sections

              delegate: RailButton {
                required property var modelData
                glyphKind: String(modelData.key)
                label: String(modelData.railLabel || modelData.label)
                selected: win.currentSection !== null && win.currentSection.key === modelData.key
                phase: OverviewStore.bar && OverviewStore.bar.sections && OverviewStore.bar.sections[modelData.key] && OverviewStore.bar.sections[modelData.key].phase ? String(OverviewStore.bar.sections[modelData.key].phase) : ""
                onActivated: win.openSection(String(modelData.key))
              }
            }
          }
        }

        // ---- page column -----------------------------------------------------
        Rectangle {
          id: pageCol
          width: 210
          height: parent.height
          color: Theme.bgDeep

          // The selected section's name; the app's own name on the Overview, where
          // the brand text moved when the old sidebar's wordmark row went away.
          Text {
            id: colHeader
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: Theme.pad
            text: win.currentSection === null ? "System Settings" : String(win.currentSection.label)
            color: Theme.text
            font.pointSize: Theme.fontL
            font.bold: true
            elide: Text.ElideRight
          }

          // Quiet global search. While it holds text the column shows results from
          // every section; Escape clears then hands focus back to the shell's
          // keyboard Item, the same hand-back ModalLayer's prompt does.
          TextField {
            id: searchField
            anchors.top: colHeader.bottom
            anchors.topMargin: Theme.padS
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Theme.padS
            anchors.rightMargin: Theme.padS
            placeholderText: "Search settings"
            color: Theme.text
            placeholderTextColor: Theme.disabledText
            font.pointSize: Theme.fontM
            background: Rectangle {
              color: Theme.card
              radius: Theme.radius - 4
            }
            onTextChanged: win.searchHi = 0
            Keys.onPressed: event => {
              if (event.key === Qt.Key_Escape) {
                if (text !== "")
                  text = "";
                else
                  keys.forceActiveFocus();
                event.accepted = true;
              } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                win.openSearchResult(win.searchHi);
                event.accepted = true;
              } else if (event.key === Qt.Key_Down) {
                win.searchHi = Math.min(win.searchHi + 1, Math.max(0, win.searchResults.length - 1));
                event.accepted = true;
              } else if (event.key === Qt.Key_Up) {
                win.searchHi = Math.max(win.searchHi - 1, 0);
                event.accepted = true;
              }
            }
          }

          Flickable {
            id: navFlick
            anchors.top: searchField.bottom
            anchors.bottom: footer.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: Theme.padS
            anchors.rightMargin: Theme.padS
            anchors.topMargin: Theme.padS
            clip: true
            contentHeight: pageListCol.implicitHeight + Theme.padS
            boundsBehavior: Flickable.StopAtBounds
            // Frozen during a drag: the column must never steal the grab from a
            // grip (preventStealing on the handles is the other half of that
            // contract).
            interactive: !DragController.active

            // The workspaces roster can be taller than the window, so a drag aimed
            // at a row below the fold needs the column to move under the captured
            // pointer: hovering the column's top or bottom edge mid-drag scrolls it.
            Timer {
              interval: 16
              repeat: true
              running: DragController.active
              onTriggered: {
                if (DragController.x > rail.width + pageCol.width + 20)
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
              id: pageListCol
              anchors.left: parent.left
              anchors.right: parent.right
              spacing: 2

              // ---- global search results, shown while the field holds text ----
              Repeater {
                model: win.searching ? win.searchResults : []

                delegate: SearchRow {
                  required property var modelData
                  required property int index
                  label: String(modelData.label)
                  sectionLabel: String(modelData.section)
                  hi: index === win.searchHi
                  width: pageListCol.width
                  onActivated: win.openSearchResult(index)
                }
              }

              Text {
                visible: win.searching && win.searchResults.length === 0
                width: pageListCol.width
                leftPadding: 6
                topPadding: 4
                text: "Nothing matches. Search covers every section's pages."
                color: Theme.disabledText
                font.pointSize: Theme.fontS
                wrapMode: Text.Wrap
              }

              // ---- the Overview's one row -------------------------------------
              NavRow {
                visible: !win.searching && win.currentSection === null
                label: "Overview"
                pageKey: "overview"
                width: pageListCol.width
              }

              // ---- a plain section's declared pages ---------------------------
              Repeater {
                model: !win.searching && win.currentSection !== null && win.currentSection.sidebarSource === undefined ? (win.currentSection.pages || []) : []

                delegate: Column {
                  id: pageEntry
                  required property var modelData
                  required property int index
                  readonly property var pages: win.currentSection !== null ? (win.currentSection.pages || []) : []
                  readonly property bool startsGroup: modelData.group !== undefined && modelData.group !== "" && (index === 0 || pages[index - 1].group !== modelData.group)
                  width: pageListCol.width
                  spacing: 0

                  GroupLabel {
                    visible: pageEntry.startsGroup
                    text: pageEntry.startsGroup ? String(pageEntry.modelData.group) : ""
                  }

                  NavRow {
                    label: String(pageEntry.modelData.label)
                    pageKey: (win.currentSection !== null ? win.currentSection.key : "") + ":" + pageEntry.modelData.key
                    width: pageEntry.width
                  }
                }
              }

              // ---- the workspaces section's own rows --------------------------
              // Renders its whole roster itself, Layouts included; nothing else is
              // drawn for it here so no row appears twice. Active while the section
              // is selected, hidden but alive during a search so typing does not
              // rebuild the drop targets.
              Loader {
                readonly property bool wanted: win.currentSection !== null && win.currentSection.sidebarSource !== undefined
                active: wanted
                visible: wanted && !win.searching
                width: pageListCol.width
                source: win.currentSection !== null && win.currentSection.sidebarSource !== undefined ? win.currentSection.dir + "/" + win.currentSection.sidebarSource : ""
                onStatusChanged: {
                  if (status === Loader.Error)
                    win.lastError = "Section rows failed to load: " + source;
                }
              }
            }
          }

          // The liveness footer: how fresh the rollup is, and one quiet door to the
          // key map. The full map lives in the "keys" Docs topic, never as footer
          // prose — a wrapping key list read as clutter, and every new key made it
          // worse. No Refresh button — Ctrl+R is the manual override.
          Column {
            id: footer
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Theme.pad
            spacing: 5

            // Anchored, not a free Row: the dot and the info affordance pin to the
            // edges and the text elides between them, so the row can never overflow
            // the column however long the stale sentence gets.
            Item {
              width: parent.width
              height: 16

              Rectangle {
                id: liveDot
                width: 7
                height: 7
                radius: 3.5
                color: !OverviewStore.started ? Theme.off : OverviewStore.stale ? Theme.warn : Theme.good
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                // Names the ROLLUP deliberately: sections have their own event-driven
                // freshness, and this row only describes the dot beside it.
                text: !OverviewStore.started ? "rollup idle" : OverviewStore.stale ? "rollup not answering" : "rollup · 30s poll"
                color: Theme.subtext
                font.pointSize: Theme.fontS
                elide: Text.ElideRight
                anchors.left: liveDot.right
                anchors.leftMargin: 6
                anchors.right: liveInfo.left
                anchors.rightMargin: 6
                anchors.verticalCenter: parent.verticalCenter
              }

              InfoDot {
                id: liveInfo
                topic: "overview.health"
                size: 13
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            Text {
              text: "keyboard shortcuts"
              color: kbMouse.containsMouse ? Theme.subtext : Theme.disabledText
              font.pointSize: Theme.fontS - 1

              MouseArea {
                id: kbMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Modals.info("keys")
              }
            }
          }
        }

        // ---- content ---------------------------------------------------------
        Rectangle {
          width: parent.width - rail.width - pageCol.width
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
      // The rail's health dots read the rollup at all times, so the overview store
      // starts with the window — one cheap CLI read per 30s. The section stores
      // keep the visit-to-start contract via startFor.
      OverviewStore.start();
      startFor(Nav.current);
    }
  }

  // A sub-group heading within a section's page list (the devices groups), one step
  // quieter than the column header.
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

  // One rail entry: drawn glyph over an elided label, the house selection idiom
  // (selection fill plus the accent edge bar), and an attention dot top-right that
  // exists only while the section's rollup phase is warn or bad — an attention
  // flag, never a status lamp. Everything it needs arrives as properties: inline
  // components cannot see outer ids.
  component RailButton: Rectangle {
    id: rbtn
    property string glyphKind: ""
    property string label: ""
    property bool selected: false
    property string phase: ""
    signal activated

    width: 68
    height: 52
    radius: Theme.radius - 2
    color: selected ? Theme.selection : (rbMouse.containsMouse ? Theme.cardHi : "transparent")

    Rectangle {
      visible: rbtn.selected
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      anchors.topMargin: 8
      anchors.bottomMargin: 8
      width: 3
      radius: 1.5
      color: Theme.accent
    }

    SectionGlyph {
      kind: rbtn.glyphKind
      size: 20
      color: rbtn.selected ? Theme.accent : Theme.subtext
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.top: parent.top
      anchors.topMargin: 7
    }

    Text {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.leftMargin: 3
      anchors.rightMargin: 3
      anchors.bottom: parent.bottom
      anchors.bottomMargin: 5
      text: rbtn.label
      color: rbtn.selected ? Theme.accent : Theme.subtext
      font.pointSize: Theme.fontS - 2
      font.bold: rbtn.selected
      elide: Text.ElideRight
      horizontalAlignment: Text.AlignHCenter
    }

    Rectangle {
      visible: rbtn.phase === "warn" || rbtn.phase === "bad"
      width: 6
      height: 6
      radius: 3
      color: rbtn.phase === "bad" ? Theme.error : Theme.warn
      anchors.top: parent.top
      anchors.right: parent.right
      anchors.topMargin: 4
      anchors.rightMargin: 4
    }

    MouseArea {
      id: rbMouse
      anchors.fill: parent
      hoverEnabled: true
      enabled: !DragController.active
      cursorShape: Qt.PointingHandCursor
      onClicked: rbtn.activated()
    }
  }

  // One global search hit: the page's label over its section's name. The keyboard
  // cursor (hi) and hover share the lift; selection stays the current page's idiom
  // in the rows, not here — a result is a destination, not a state.
  component SearchRow: Rectangle {
    id: srow
    property string label: ""
    property string sectionLabel: ""
    property bool hi: false
    signal activated

    height: 38
    radius: Theme.radius - 4
    color: hi || srMouse.containsMouse ? Theme.cardHi : "transparent"

    Column {
      anchors.left: parent.left
      anchors.leftMargin: 10
      anchors.right: parent.right
      anchors.rightMargin: 6
      anchors.verticalCenter: parent.verticalCenter
      spacing: 0

      Text {
        width: parent.width
        text: srow.label
        color: Theme.text
        font.pointSize: Theme.fontM
        elide: Text.ElideRight
      }

      Text {
        width: parent.width
        text: srow.sectionLabel
        color: Theme.subtext
        font.pointSize: Theme.fontS - 1
        elide: Text.ElideRight
      }
    }

    MouseArea {
      id: srMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: srow.activated()
    }
  }
}
