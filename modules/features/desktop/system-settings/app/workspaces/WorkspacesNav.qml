// The workspaces section's view of navigation. In the monolith, Nav.current holds a
// section-qualified key: this section's keys are the standalone app's keys behind the
// prefix, so "workspaces:desktop:3@DP-2" is what the old app called "desktop:3@DP-2".
// Everything inside the section reads and writes the LOCAL, unprefixed form through
// `local` and setLocal, so the pages and rows port over without learning the prefix.
//
// This singleton also carries the section's dynamic page list and the
// selection-follow contract from the standalone shell: the shown page follows the
// session's active workspace until the user picks a page by hand, snapping back on
// the next external change, and a page whose subject vanished falls back to one that
// exists. The one monolith rule layered on top: Nav.current is only ever rewritten
// while the CURRENT key is already a workspaces key — this section never yanks the
// user out of another section.
pragma Singleton
import QtQuick
import Quickshell
import qs
import qs.workspaces

Singleton {
  id: root

  // The section's Nav prefix, shared with the shell's registry descriptor.
  readonly property string prefix: "workspaces:"

  // Nav.current with the prefix stripped; empty when another section is current.
  readonly property string local: Nav.current.indexOf(prefix) === 0 ? Nav.current.slice(prefix.length) : ""

  function setLocal(k) {
    Nav.current = prefix + k;
  }

  // The section's page roster, in sidebar order, in LOCAL form: the workspaces
  // (one key per desktop, per display set), the recovery groups, the loose page
  // while any lanes are loose, the layouts hub, then one key per saved layout.
  // Keys reuse the plugin's own qualified-label form: "desktop:2" is the primary
  // set, "desktop:2@DP-2" another display's, so one parse rule covers both
  // everywhere a key is read.
  readonly property var pageKeys: {
    var keys = [];
    const sets = WorkspaceStore.sets.length > 0 ? WorkspaceStore.sets : [{
        "key": "",
        "desktops": WorkspaceStore.desktops
      }];
    for (var s = 0; s < sets.length; s++) {
      const sk = String(sets[s].key || "");
      const dl = sets[s].desktops || [];
      for (var i = 0; i < dl.length; i++)
        keys.push("desktop:" + dl[i].label + (sk !== "" ? "@" + sk : ""));
    }
    for (var r = 0; r < WorkspaceStore.recovery.length; r++)
      keys.push("recovery:" + WorkspaceStore.recovery[r].recKey);
    if (WorkspaceStore.loose.length > 0)
      keys.push("loose");
    keys.push("layouts");
    for (var p = 0; p < WorkspaceStore.presets.length; p++)
      keys.push("layout:" + WorkspaceStore.presets[p].preset);
    return keys;
  }

  // Follow the session's active workspace; hand-picked pages hold until the next
  // external switch. Tracked even while another section is shown, so entering this
  // section later does not read a stale "external change" and yank the selection.
  property string lastActive: ""

  Connections {
    target: WorkspaceStore

    function onModelChanged() {
      // Follow the set holding the keyboard: its active workspace's page,
      // qualified when the keyboard is on another display's set.
      const fSet = WorkspaceStore.setOf(WorkspaceStore.focusedSet);
      const fAct = fSet !== null && fSet.activeDesktop ? String(fSet.activeDesktop) : (WorkspaceStore.model && WorkspaceStore.model.activeDesktop ? String(WorkspaceStore.model.activeDesktop) : "");
      const fSuffix = WorkspaceStore.focusedSet !== "" ? "@" + WorkspaceStore.focusedSet : "";
      const act = fAct !== "" ? fAct + fSuffix : "";
      const newborn = WorkspaceStore.selectNewestOver >= 0 && WorkspaceStore.desktops.length > WorkspaceStore.selectNewestOver;

      if (root.local === "") {
        // Another section is current: keep the bookkeeping fresh, never touch
        // Nav. A satisfied newborn selection is consumed rather than left to
        // hijack the page the next time this section is entered.
        if (newborn)
          WorkspaceStore.selectNewestOver = -1;
        if (act !== "")
          root.lastActive = act;
        return;
      }

      // A create dispatched from here selects its newborn page the moment the
      // model shows more workspaces than existed at dispatch.
      if (newborn) {
        WorkspaceStore.selectNewestOver = -1;
        if (act !== "")
          root.lastActive = act; // the create did not switch; do not double-fire the follow
        root.setLocal("desktop:" + WorkspaceStore.desktops[WorkspaceStore.desktops.length - 1].label);
        return;
      }
      if (root.lastActive === "") {
        // First model read with this section already current (a cold launch aimed
        // here by `system-settings gui workspaces:...`): seed the follow state
        // instead of treating the startup active workspace as an external switch
        // that would yank the requested page.
        root.lastActive = act;
      } else if (act !== "" && act !== root.lastActive) {
        root.lastActive = act;
        root.setLocal("desktop:" + act);
        return;
      }
      // The validity net: a page whose workspace vanished, or a loose page with
      // nothing loose, falls back to the active workspace.
      if (root.local.indexOf("desktop:") === 0) {
        if (root.pageKeys.indexOf(root.local) === -1)
          root.setLocal(act !== "" ? "desktop:" + act : "layouts");
      } else if (root.local.indexOf("recovery:") === 0) {
        if (root.pageKeys.indexOf(root.local) === -1)
          root.setLocal(act !== "" ? "desktop:" + act : "layouts");
      } else if (root.local === "loose" && WorkspaceStore.loose.length === 0) {
        root.setLocal(act !== "" ? "desktop:" + act : "layouts");
      }
    }

    function onPresetsChanged() {
      // A layout page whose file was deleted falls back to the hub. local is a
      // workspaces key by construction here, so this can never move another
      // section's page.
      if (root.local.indexOf("layout:") === 0) {
        const n = root.local.slice(7);
        var ok = false;
        for (var i = 0; i < WorkspaceStore.presets.length; i++) {
          if (String(WorkspaceStore.presets[i].preset) === n)
            ok = true;
        }
        if (!ok)
          root.setLocal("layouts");
      }
    }
  }
}
