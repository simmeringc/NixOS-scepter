// Launcher provider: the window switcher. ">dwin" is scoped to the CURRENT desktop -
// it skips every window whose workspace is parked on the hidden output, so the list
// only offers windows you can actually see from here. ">win" is the global list,
// every desktop: it took the command over from Noctalia's built-in WindowsProvider
// (gated off by appLauncher.enableWindowsSearch via
// switcher-cycle/launcher-cycle-session.patch) because the stock activation focuses a
// parked window in place, landing keyboard focus on the invisible parking output -
// activation here routes through Main.qml's focusWindowAnywhere, which switches to
// the window's desktop first. Both commands are what the Alt+Tab / Hyper+Tab
// hold-to-cycle chords open (Main.qml switcherChord). handleSearch is on, so PLAIN
// launcher searches also surface current-desktop windows; the built-in provider's
// global rows stay off for the same leak reason.
import QtQuick
import Quickshell
import qs.Commons
import qs.Services.Compositor

Item {
  id: root

  property var pluginApi: null

  // Must match Main.qml's parkOutput and my.desktop.niri.parkingOutput (niri.nix).
  readonly property string parkOutput: "DP-1"

  property string name: "Desktop Windows"
  property var launcher: null
  property bool handleSearch: true
  property string supportedLayouts: "list"
  property string iconMode: Settings.data.appLauncher.iconMode

  function init() {
    Logger.d("DesktopWindowsProvider", "Initialized");
  }

  function handleCommand(searchText) {
    return searchText.startsWith(">dwin") || searchText.startsWith(">win");
  }

  function commands() {
    return [
          {
            "name": ">dwin",
            "description": "Windows on the current desktop",
            "icon": iconMode === "tabler" ? "app-window" : "preferences-system-windows",
            "isTablerIcon": true,
            "isImage": false,
            "onActivate": function () {
              launcher.setSearchText(">dwin ");
            }
          },
          {
            "name": ">win",
            "description": "Windows on every desktop",
            "icon": iconMode === "tabler" ? "app-window" : "preferences-system-windows",
            "isTablerIcon": true,
            "isImage": false,
            "onActivate": function () {
              launcher.setSearchText(">win ");
            }
          }
        ];
  }

  // Workspace ids living on the parking output; windows there are on hidden desktops.
  function parkedWorkspaceIds() {
    var ids = [];
    for (var i = 0; i < CompositorService.workspaces.count; i++) {
      const ws = CompositorService.workspaces.get(i);
      if (ws.output === parkOutput)
        ids.push(ws.id);
    }
    return ids;
  }

  function getResults(query) {
    if (!query)
      return [];

    var trimmed = query.trim();
    var searchTerm;
    var global = false;
    if (trimmed.startsWith(">dwin")) {
      searchTerm = trimmed.substring(5).trim();
    } else if (trimmed.startsWith(">win")) {
      global = true;
      searchTerm = trimmed.substring(4).trim();
    } else {
      // Plain launcher search (handleSearch): same rule as the built-in provider,
      // at least two characters before window rows appear.
      if (trimmed.length < 2)
        return [];
      searchTerm = trimmed;
    }

    const parked = global ? [] : parkedWorkspaceIds();
    var items = [];
    for (var i = 0; i < CompositorService.windows.count; i++) {
      const win = CompositorService.windows.get(i);
      if (parked.indexOf(win.workspaceId) !== -1)
        continue;
      items.push({
                   "id": win.id,
                   "title": win.title || "",
                   "appId": win.appId || "",
                   "isFocused": win.isFocused
                 });
    }

    if (searchTerm.length > 0) {
      const results = FuzzySort.go(searchTerm, items, {
                                     "keys": ["title", "appId"],
                                     "limit": 10
                                   });
      items = results.map(r => r.obj);
    } else if (!trimmed.startsWith(">dwin") && !global) {
      // Plain search with too little typed; both command modes list everything.
      return [];
    }

    // Bare menu (no filter): rotate so the focused window leads. Cyclic order is
    // unchanged - the forward neighbor is row 1, the backward one the last row - but
    // pinning the focused window to row 0 is what makes a fast chord tap safe: a
    // release that beats the preselect commits row 0, and a row-0 self-commit is
    // redirected to the intended neighbor below.
    var cycleNeighbors = null;
    if (searchTerm.length === 0) {
      var fi = -1;
      for (var r = 0; r < items.length; r++) {
        if (items[r].isFocused) {
          fi = r;
          break;
        }
      }
      if (fi > 0)
        items = items.slice(fi).concat(items.slice(0, fi));
      if (fi !== -1 && items.length > 1)
        cycleNeighbors = ({ "fwd": items[1].id, "back": items[items.length - 1].id });
    }

    var launcherItems = [];
    for (var j = 0; j < items.length; j++) {
      const entry = items[j];
      var iconName = entry.appId;
      const appEntry = ThemeIcons.findAppEntry(entry.appId);
      if (appEntry && appEntry.icon)
        iconName = appEntry.icon;
      launcherItems.push({
                           "name": entry.title || entry.appId,
                           "description": entry.appId,
                           "icon": iconName || "application-x-executable",
                           "isTablerIcon": false,
                           "badgeIcon": "app-window",
                           "_score": 0,
                           "provider": root,
                           "windowId": entry.id,
                           "onActivate": createActivateHandler(entry, entry.isFocused ? cycleNeighbors : null)
                         });
    }
    return launcherItems;
  }

  // neighbors is non-null only on the focused window's own row in a bare chord menu.
  // Committing that row in a chord session that never stepped can only be the tap
  // race - the Alt release landed after the keyboard grab but before the preselect
  // moved the selection off row 0 - so the activation is redirected to the neighbor
  // in the chord's direction (Main.qml lastSwitcherDir / switcherTapPending). Once
  // the session steps, types, or outlives the preselect window, the flag is down and
  // choosing the focused row deliberately stays a stay-put. Known misfire: a mouse
  // click on the focused row inside the first ~400ms of a chord menu also redirects.
  function createActivateHandler(windowEntry, neighbors) {
    return function () {
      if (launcher)
        launcher.close();
      Qt.callLater(() => {
                     // Main.qml switches to a parked window's desktop before focusing
                     // it; a plain focus there would land on the invisible parking
                     // output. Visible windows take the plain path inside it.
                     const main = pluginApi ? pluginApi.mainInstance : null;
                     var targetId = windowEntry.id;
                     if (neighbors !== null && main && main.switcherTapPending === true)
                       targetId = main.lastSwitcherDir < 0 ? neighbors.back : neighbors.fwd;
                     if (main && main.focusWindowAnywhere) {
                       main.focusWindowAnywhere(targetId);
                       return;
                     }
                     for (var i = 0; i < CompositorService.windows.count; i++) {
                       const win = CompositorService.windows.get(i);
                       if (win.id === targetId) {
                         CompositorService.focusWindow(win);
                         break;
                       }
                     }
                   });
    };
  }
}
