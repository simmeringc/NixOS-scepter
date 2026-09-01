// The workspaces section's own sidebar rows, loaded by the shell in place of a
// declared page list: one entry per workspace (with insertion gaps and the + row),
// the recovery groups, the loose page while any lanes are loose, and the saved
// layouts. The rows are drop targets — a cross-page drag lands on the entry that
// stands in for its page — which is why this section renders its own rail instead
// of a static roster.
//
// The shell draws the section's "Workspaces" heading above this loader, so the
// per-set labels here appear only once a second display splits the strip into
// device-named groups. Width comes from the shell's Loader; nothing here assumes
// the rail's pixel width.
//
// Loading this file starts the store: the rows are always visible and are live
// drop targets, so the section's collectors run with the window. Deliberate, and
// the recorded exception to the monolith's visit-to-start rule. It also hands the
// root DragController this store's freeze hook, so a drag in any section queues
// this model's refreshes instead of letting a rebuild destroy the DropArea under
// the pointer.
import QtQuick
import qs
import qs.workspaces

Column {
  id: sroot
  spacing: 3

  Component.onCompleted: {
    WorkspaceStore.start();
    DragController.freezeStore = WorkspaceStore;
  }

  // Mutations answer, and the answer is shown: the store's success sentence
  // ("Moved Email to 2 - Trading") lands directly under the section header, the
  // one spot in this group that is on screen whenever the group is. Refusals go
  // to the window's error bar instead, verbatim.
  Text {
    visible: WorkspaceStore.notice !== ""
    width: sroot.width
    leftPadding: 6
    topPadding: 2
    text: WorkspaceStore.notice
    color: Theme.subtext
    font.pointSize: Theme.fontS
    wrapMode: Text.Wrap
  }

  // One group per display's set, primary first. With a single set the shell's own
  // section heading covers it and the label stays hidden; a second display gives
  // every group its device name.
  Repeater {
    model: WorkspaceStore.sets.length > 0 ? WorkspaceStore.sets : [{
        "key": "",
        "device": "",
        "desktops": WorkspaceStore.desktops
      }]

    delegate: Column {
      id: setSection

      required property var modelData
      required property int index

      readonly property string setKey: String(modelData.key || "")
      width: sroot.width
      spacing: 3

      SectionLabel {
        visible: WorkspaceStore.sets.length > 1
        text: String(setSection.modelData.device || setSection.modelData.output || "Workspaces")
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

  // The recovery area: offline displays whose workspace sets are waiting. Absent
  // while nothing waits — a section for an empty state is a dead control.
  SectionLabel {
    visible: WorkspaceStore.recovery.length > 0
    text: "Recovery"
  }

  Repeater {
    model: WorkspaceStore.recovery

    delegate: NavRow {
      required property var modelData
      label: String(modelData.device || modelData.fromKey) + " · " + (modelData.workspaces || []).length
      pageKey: "recovery:" + modelData.recKey
      width: sroot.width
    }
  }

  NavRow {
    visible: WorkspaceStore.loose.length > 0
    label: "Not in a workspace"
    pageKey: "loose"
    width: sroot.width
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
    width: sroot.width
  }

  Repeater {
    model: WorkspaceStore.presets

    delegate: LayoutEntry {
      required property var modelData
      preset: modelData
      width: sroot.width
    }
  }

  // A sub-group heading inside the section: small caps, quiet, structure not
  // content. The asymmetric padding is the section rhythm — more air above than
  // below, so the label binds to what follows it.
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
    property int deskCount: WorkspaceStore.desktops.length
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
      text: newRow.atCap ? "+ New workspace — ten is the ceiling" : (newDrop.containsDrag ? (DragController.kind === "window" ? "+ new workspace for this window" : (DragController.kind === "desktop" ? "move the workspace to this display" : "+ new workspace from this lane")) : "+ New workspace")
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
          Modals.inline("Ten workspaces is the ceiling", "The digit chords address workspaces positionally per display and end at Mod+Alt+0, so an eleventh workspace would be one no key can reach. Close a workspace to make room.");
          return;
        }
        if (!WorkspaceStore.busy)
          WorkspaceStore.createDesktop("", "", "Workspace created — it is the last entry in its section", newRow.setKey);
      }
    }

    DropArea {
      id: newDrop
      anchors.fill: parent
      keys: ["window", "lane", "desktop"]
      enabled: !WorkspaceStore.busy && !newRow.atCap

      onDropped: {
        const p = DragController.payload;
        if (DragController.kind === "window" && p && p.id !== undefined && p.id !== -1)
          WorkspaceStore.createDesktop("window", p.id, "New workspace created for " + (p.app || "the window"), newRow.setKey);
        else if (DragController.kind === "lane" && p && p.name)
          // Raw name: the CLI wrapper URI-encodes exactly once.
          WorkspaceStore.createDesktop("lane", String(p.name), "New workspace created from the lane", newRow.setKey);
        else if (DragController.kind === "desktop" && p && p.position !== undefined && String(p.set || "") !== newRow.setKey)
          // A workspace from ANOTHER display: the row is exactly where the move
          // lands (moveDesktopTo appends). Same-set grips are the gaps' reorder.
          WorkspaceStore.moveDesktopTo(p.position, String(p.set || ""), newRow.setKey, (p.active ? "Moving " : "Moved ") + (p.display || ("workspace " + p.label)) + " to the end of this display's list");
      }
    }
  }

  // One saved layout in the sidebar: click opens its page. The quiet count keeps
  // the list scannable without reading names twice.
  component LayoutEntry: Rectangle {
    id: layoutRow
    property var preset: ({})
    readonly property string name: preset && preset.preset ? String(preset.preset) : ""
    readonly property bool selected: WorkspacesNav.local === "layout:" + name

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
      onClicked: WorkspacesNav.setLocal("layout:" + layoutRow.name)
    }
  }

  // A plain page entry (loose, layouts, recovery groups): same selection language
  // as the workspace entries — accent edge bar and selection fill — minus their
  // grip and drops. pageKey is the LOCAL, unprefixed key.
  component NavRow: Rectangle {
    id: navRow
    property string label: ""
    property string pageKey: ""
    readonly property bool selected: WorkspacesNav.local === pageKey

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
      onClicked: WorkspacesNav.setLocal(navRow.pageKey)
    }
  }
}
