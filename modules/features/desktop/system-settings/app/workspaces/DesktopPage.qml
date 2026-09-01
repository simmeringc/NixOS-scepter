// One workspace's page: its lanes as proportional strips with insertion gaps,
// and — when this workspace is on screen — the new-workspace drop zone. Cross-desktop
// moves happen by dropping on a SIDEBAR entry; this page owns arrangement within
// the workspace, which is why it never scrolls past a handful of strips.
//
// Switching the session here is an explicit button, not a click on the name: the
// name's click selects pages in the sidebar, and a same-gesture that also moved
// the whole session was two meanings on one target.
import QtQuick
import qs
import qs.workspaces

Item {
  id: root

  // Which workspace this page shows, read straight off the section's local nav key
  // so the one loaded page follows sidebar selection without a Loader round trip.
  // The key carries the plugin's own qualified form: "desktop:2" primary,
  // "desktop:2@DP-2" another display's set.
  readonly property string navRef: WorkspacesNav.local.indexOf("desktop:") === 0 ? WorkspacesNav.local.slice(8) : ""
  readonly property string desktopLabel: navRef.indexOf("@") === -1 ? navRef : navRef.slice(0, navRef.indexOf("@"))
  readonly property string setKey: navRef.indexOf("@") === -1 ? "" : navRef.slice(navRef.indexOf("@") + 1)

  readonly property var desk: {
    const st = WorkspaceStore.setOf(setKey);
    const dl = st !== null ? (st.desktops || []) : WorkspaceStore.desktops;
    for (var i = 0; i < dl.length; i++) {
      if (String(dl[i].label) === desktopLabel)
        return dl[i];
    }
    return null;
  }
  readonly property bool isActive: desk !== null && desk.active === true
  readonly property var lanes: desk !== null && desk.lanes ? desk.lanes : []
  readonly property int position: desk !== null && desk.position ? desk.position : -1

  // Divide the height between this workspace's strips. Headers and zones come off
  // the top; floored so many lanes scroll inside their own strips' page via
  // the outer Flickable, capped so one lane does not become a billboard.
  readonly property int stripHeight: {
    var n = Math.max(1, lanes.length);
    var overhead = 60 + n * 66 + 44;
    return Math.max(110, Math.min(440, (height - overhead) / n));
  }

  Text {
    visible: root.desk === null
    anchors.centerIn: parent
    text: WorkspaceStore.ready ? "This workspace is gone." : "reading layout…"
    color: Theme.disabledText
    font.pointSize: Theme.fontM
  }

  Flickable {
    anchors.fill: parent
    visible: root.desk !== null
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentHeight: col.implicitHeight + Theme.pad

    Column {
      id: col
      width: parent.width
      spacing: 2

      // Identity left, actions right — the actions are a cluster, not part of the
      // title's sentence, and inline they crowded the name.
      Item {
        width: col.width
        height: Math.max(nameText.implicitHeight, 34) + Theme.padS

        Row {
          id: titleRow
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          spacing: Theme.padS

          Text {
            id: nameText
            text: root.desk ? String(root.desk.display || "") : ""
            color: root.isActive ? Theme.accent : Theme.text
            font.pointSize: Theme.fontXL
            font.bold: true
            elide: Text.ElideRight
            width: Math.min(implicitWidth, col.width - actionRow.width - 140)
            anchors.verticalCenter: parent.verticalCenter

            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onDoubleClicked: Modals.prompt({
                                               title: "Rename workspace",
                                               body: "The name only. Its index stays in front of it, here and on the bar.",
                                               value: root.desk ? String(root.desk.name || "") : "",
                                               placeholder: "Workspace",
                                               run: function (name) {
                                                 WorkspaceStore.renameDesktop(root.position, name, root.setKey);
                                               }
                                             })
            }
          }

          InfoDot {
            topic: "workspace"
            anchors.verticalCenter: parent.verticalCenter
          }

          Rectangle {
            visible: root.isActive
            anchors.verticalCenter: parent.verticalCenter
            implicitWidth: activeLabel.implicitWidth + 10
            implicitHeight: activeLabel.implicitHeight + 4
            radius: 4
            color: Theme.selection

            Text {
              id: activeLabel
              anchors.centerIn: parent
              text: "on screen"
              color: Theme.accent
              font.pointSize: Theme.fontS - 1
            }
          }
        }

        Row {
          id: actionRow
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          spacing: Theme.padS

          AButton {
            visible: !root.isActive
            label: "Switch here"
            accent: true
            enabled_: !WorkspaceStore.busy && root.position > 0
            onClicked: WorkspaceStore.switchToDesktop(root.position, root.setKey)
          }

          AButton {
            id: moveDisplayBtn
            // The cross-display drop's menu twin (the style guide's rule: where a
            // menu duplicates a drag, that is the point). The on-screen workspace
            // moves too — the plugin switches to the neighbour first. With a
            // single display there is nowhere to move to.
            visible: WorkspaceStore.sets.length > 1
            label: "Move to display ▾"
            enabled_: !WorkspaceStore.busy && root.position > 0
            onClicked: {
              var items = [];
              const disp = root.desk ? String(root.desk.display || "") : "";
              const sets = WorkspaceStore.sets;
              for (var s = 0; s < sets.length; s++) {
                const sk = String(sets[s].key || "");
                if (sk === root.setKey)
                  continue;
                (function (ddKey, ddDev, ddCount, ddOff) {
                  // An offline set is listed but says so: the model keeps offline
                  // displays' sets visible, and a pick would only refuse.
                  const full = ddCount >= 10;
                  items.push({
                               "label": ddDev,
                               "hint": ddOff ? "offline" : (full ? "full" : ""),
                               "enabled": !ddOff && !full,
                               "run": function () {
                                 WorkspaceStore.moveDesktopTo(root.position, root.setKey, ddKey, (root.isActive ? "Moving " : "Moved ") + disp + " to the end of " + ddDev + "'s list");
                               }
                             });
                })(sk, String(sets[s].device || sets[s].output || "the primary display"), (sets[s].desktops || []).length, sets[s].online === false);
              }
              const p = moveDisplayBtn.mapToItem(null, 0, moveDisplayBtn.height + 4);
              Menus.openAt("Move " + disp + " to", items, p.x, p.y);
            }
          }

          AButton {
            // Layout capture is primary-set scoped for now; a secondary set's
            // shape is recoverable through the recovery area instead.
            visible: root.setKey === ""
            label: "Save layout"
            enabled_: !WorkspaceStore.busy
            onClicked: {
              // Prefill a usable slug from the workspace's name so Save is one
              // Enter away; the CLI enforces the same alphabet either way.
              var seed = root.desk && root.desk.name ? String(root.desk.name) : "";
              seed = seed.toLowerCase().replace(/[^a-z0-9._-]+/g, "-").replace(/^-+|-+$/g, "");
              if (seed === "")
                seed = "workspace-" + root.desktopLabel;
              Modals.prompt({
                             title: "Save this workspace as a layout",
                             body: "Captures workspace " + root.desktopLabel + " — its lanes, windows, sizes and launch commands — into the repo. Commit after saving.",
                             value: seed,
                             placeholder: "name",
                             actionLabel: "Save",
                             run: function (name) {
                               WorkspaceStore.captureDesktop(name, root.desktopLabel);
                             }
                           });
            }
          }

          AButton {
            label: "Close workspace"
            danger: true
            enabled_: !WorkspaceStore.busy && root.position > 0
            onClicked: {
              var n = 0;
              for (var i = 0; i < root.lanes.length; i++)
                n += root.lanes[i].count || 0;
              Modals.confirm({
                              title: "Close " + (root.desk ? String(root.desk.display || "") : "") + "?",
                              body: n > 0 ? "Asks all " + n + (n === 1 ? " window" : " windows") + " to close — apps with unsaved work get to prompt — and the workspace removes itself once empty." : "The workspace is empty; it is removed now.",
                              detail: root.isActive ? "This is the on-screen desktop: you are switched to its neighbor first. The last desktop standing is kept, just emptied." : "",
                              actionLabel: "Close workspace",
                              danger: true,
                              run: function () {
                                WorkspaceStore.closeDesktop(root.position, n > 0 ? "Asked " + n + (n === 1 ? " window" : " windows") + " to close; the workspace removes itself when empty" : "Workspace removed", root.setKey);
                              }
                            });
            }
          }
        }
      }

      Text {
        text: "Double-click the name to rename. Drag lanes by their grips; hover one for its close button; drop windows on strips, gaps, or sidebar workspaces."
        color: Theme.disabledText
        font.pointSize: Theme.fontS
        width: col.width
        wrapMode: Text.Wrap
      }

      Item {
        width: 1
        height: Theme.padS
      }

      Repeater {
        model: root.lanes

        delegate: Column {
          id: laneWrap
          required property var modelData
          required property int index
          width: col.width
          spacing: 2

          LaneGap {
            gapIndex: laneWrap.index + 1
            deskLabel: root.desktopLabel
            deskSetKey: root.setKey
            laneList: root.lanes
            width: col.width
          }

          LaneMap {
            lane: laneWrap.modelData
            desktopLabel: root.desktopLabel
            setKey: root.setKey
            width: col.width
            showColumnHelp: laneWrap.index === 0
            showLaneHelp: laneWrap.index === 0
            stripHeight: root.stripHeight
          }
        }
      }

      LaneGap {
        gapIndex: root.lanes.length + 1
        deskLabel: root.desktopLabel
        deskSetKey: root.setKey
        laneList: root.lanes
        width: col.width
      }

      Text {
        visible: root.lanes.length === 0
        text: root.isActive ? "No lanes yet — drop a window below." : "No lanes. Drop a window on this page or on the sidebar entry to seed one."
        color: Theme.disabledText
        font.pointSize: Theme.fontS
        width: col.width
        wrapMode: Text.Wrap
      }

      // The new-workspace zone, on-screen workspace only: the plugin names the
      // spare and moves the window in one batch. A hidden workspace seeds through
      // its sidebar entry instead. At ten lanes the zone says so instead of
      // advertising an eleventh the digit row (which ends at Mod+0) cannot reach.
      Rectangle {
        readonly property bool laneCap: root.lanes.length >= 10
        visible: root.isActive
        width: col.width
        height: 34
        radius: Theme.radius
        color: newLaneDrop.containsDrag ? Theme.selection : "transparent"
        border.color: newLaneDrop.containsDrag ? Theme.accent : Theme.outline
        border.width: 1
        opacity: laneCap ? 0.6 : 1

        Text {
          anchors.centerIn: parent
          text: parent.laneCap ? "ten lanes is the ceiling — close one to make room" : "drop a window here for a new lane"
          color: newLaneDrop.containsDrag ? Theme.accent : Theme.disabledText
          font.pointSize: Theme.fontS
        }

        DropArea {
          id: newLaneDrop
          anchors.fill: parent
          keys: ["window"]
          enabled: !WorkspaceStore.busy && !parent.laneCap

          onDropped: {
            const p = DragController.payload;
            if (p && p.id !== undefined && p.id !== -1)
              WorkspaceStore.newLaneFor(p.id, "New lane made for " + (p.app || "the window"));
          }
        }
      }

      // A hidden workspace's whole-page fallback target: the plugin's destination
      // ladder, same as dropping on the sidebar entry, for the case where you are
      // already looking at the destination.
      Rectangle {
        visible: !root.isActive && root.desk !== null
        width: col.width
        height: 30
        radius: Theme.radius
        color: bodyDrop.containsDrag ? Theme.selection : "transparent"
        border.color: bodyDrop.containsDrag ? Theme.accent : "transparent"
        border.width: 1

        Text {
          anchors.centerIn: parent
          visible: bodyDrop.containsDrag
          text: DragController.kind === "window" ? "send window to this workspace" : "move lane to this workspace"
          color: Theme.accent
          font.pointSize: Theme.fontS
        }

        DropArea {
          id: bodyDrop
          anchors.fill: parent
          keys: ["window", "lane"]
          enabled: !WorkspaceStore.busy

          onDropped: {
            const p = DragController.payload;
            if (DragController.kind === "window" && p && p.id !== undefined && p.id !== -1)
              WorkspaceStore.sendWindow(p.id, root.desktopLabel, "Sent " + (p.app || "the window") + " to this workspace", root.setKey);
            else if (DragController.kind === "lane" && p && p.name && !(String(p.desktop) === root.desktopLabel && String(p.set || "") === root.setKey))
              WorkspaceStore.moveLane(p.name, root.desktopLabel, null, "Moved the lane here", root.setKey);
          }
        }
      }
    }
  }

  // The insertion gap between lanes: reorder within this workspace, or the
  // arrival position when the lane comes from another one. An inline
  // component is its own scope — everything arrives as a property, never through
  // an outer id (which an inline component cannot see).
  component LaneGap: Item {
    id: gap
    property int gapIndex: 1
    property string deskLabel: ""
    property string deskSetKey: ""
    property var laneList: []
    height: 8

    Rectangle {
      anchors.verticalCenter: parent.verticalCenter
      width: parent.width
      height: 2
      radius: 1
      color: Theme.accent
      visible: gapDrop.containsDrag
    }

    DropArea {
      id: gapDrop
      anchors.fill: parent
      keys: ["lane"]
      enabled: !WorkspaceStore.busy

      onDropped: {
        const p = DragController.payload;
        if (!p || !p.name)
          return;
        if (String(p.desktop) === gap.deskLabel && String(p.set || "") === gap.deskSetKey) {
          // Reorder: current display order with the dragged lane re-seated
          // at the gap. Indices are recomputed after removal, the standard
          // list-reorder arithmetic; a drop into its own slot is a no-op.
          var names = [];
          for (var i = 0; i < gap.laneList.length; i++)
            names.push(String(gap.laneList[i].name));
          const fromIx = names.indexOf(String(p.name));
          if (fromIx === -1)
            return;
          names.splice(fromIx, 1);
          var at = gap.gapIndex - 1;
          if (fromIx < gap.gapIndex - 1)
            at = gap.gapIndex - 2;
          if (at < 0)
            at = 0;
          if (at > names.length)
            at = names.length;
          if (names[at] === String(p.name))
            return;
          names.splice(at, 0, String(p.name));
          WorkspaceStore.reorderLanes(gap.deskLabel, names, gap.deskSetKey);
        } else {
          WorkspaceStore.moveLane(p.name, gap.deskLabel, gap.gapIndex, "Lane moved here", gap.deskSetKey);
        }
      }
    }
  }
}
