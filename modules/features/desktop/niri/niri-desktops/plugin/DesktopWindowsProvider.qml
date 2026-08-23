// Launcher provider: the window menus. ">dwin" is scoped to the CURRENT workspace -
// it skips every window whose lane is parked on the hidden output, so the list
// only offers windows you can actually see from here. ">win" is the global list,
// every workspace: it took the command over from Noctalia's built-in WindowsProvider
// (gated off by appLauncher.enableWindowsSearch via
// switcher-cycle/launcher-cycle-session.patch) because the stock activation focuses a
// parked window in place, landing keyboard focus on the invisible parking output -
// activation here routes through Main.qml's focusWindowAnywhere, which switches to
// the window's workspace first. Both commands are what the static window menus open
// (Main.qml windowMenu); the hold-to-cycle chords that once opened them retired for
// the quick switcher. handleSearch is on, so PLAIN
// launcher searches also surface current-workspace windows; the built-in provider's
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

  property string name: "Workspace Windows"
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
            "description": "Windows on the current workspace",
            "icon": iconMode === "tabler" ? "app-window" : "preferences-system-windows",
            "isTablerIcon": true,
            "isImage": false,
            "onActivate": function () {
              launcher.setSearchText(">dwin ");
            }
          },
          {
            "name": ">win",
            "description": "Windows on every workspace",
            "icon": iconMode === "tabler" ? "app-window" : "preferences-system-windows",
            "isTablerIcon": true,
            "isImage": false,
            "onActivate": function () {
              launcher.setSearchText(">win ");
            }
          }
        ];
  }

  // Lane ids living on the parking output; windows there are on hidden workspaces.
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
                   "isFocused": win.isFocused,
                   "workspaceId": win.workspaceId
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

    // Bare menu (no filter): the focused window leads and the rest follow in stable
    // id order, so Down from rest is "next window" and the list never shuffles
    // mid-menu. (The chord-session wheel, reverse layout and tap redirect that once
    // lived here retired with the hold-to-cycle chords; the quick switcher in
    // Main.qml owns hold-to-cycle now.)
    if (searchTerm.length === 0) {
      // Rotate around the ANCHOR, not live focus: niri reports no focused window
      // while the menu is open, so a mid-menu results rebuild keyed on isFocused
      // would lose the rotation. Main.qml captures the anchor at menu entry;
      // isFocused is only the fallback for a menu nobody anchored (typed ">win "
      // by hand).
      // Stable id order first: CompositorService.windows reorders itself across
      // focus events, so raw model order shuffles between two opens of the same
      // menu. Sorting pins the list to the same predictable order as the
      // Mod+Grave app cycle.
      items.sort((a, b) => a.id - b.id);
      const main = pluginApi ? pluginApi.mainInstance : null;
      const anchorId = main && main.switcherAnchorId !== undefined ? main.switcherAnchorId : -1;
      var fi = -1;
      for (var r = 0; r < items.length; r++) {
        if (anchorId !== -1 ? items[r].id === anchorId : items[r].isFocused) {
          fi = r;
          break;
        }
      }
      if (fi > 0)
        items = items.slice(fi).concat(items.slice(0, fi));
    }

    var launcherItems = [];
    const mainInst = pluginApi ? pluginApi.mainInstance : null;
    for (var j = 0; j < items.length; j++) {
      const entry = items[j];
      var iconName = entry.appId;
      const appEntry = ThemeIcons.findAppEntry(entry.appId);
      if (appEntry && appEntry.icon)
        iconName = appEntry.icon;
      // Where the window lives, when that disambiguates: a hidden workspace's name,
      // and the device for anything not on the primary set. A visible primary
      // window keeps today's bare appId row.
      var place = "";
      if (mainInst && mainInst.windowPlace !== undefined) {
        const wp = mainInst.windowPlace(entry.workspaceId);
        if (wp !== null) {
          if (wp.hidden && wp.deskName !== "")
            place += " · " + wp.deskName;
          if (wp.setKey !== "" && wp.setTitle !== "")
            place += " on " + wp.setTitle;
        }
      }
      launcherItems.push({
                           "name": entry.title || entry.appId,
                           "description": entry.appId + place,
                           "icon": iconName || "application-x-executable",
                           "isTablerIcon": false,
                           "badgeIcon": "app-window",
                           "_score": 0,
                           "provider": root,
                           "windowId": entry.id,
                           "onActivate": createActivateHandler(entry)
                         });
    }
    return launcherItems;
  }

  function createActivateHandler(windowEntry) {
    return function () {
      // closeImmediately, not close(): a commit must vanish the menu instantly, and
      // it is the finalizing instant path - an animated close suppressed to zero
      // duration can leave a half-closed panel holding the keyboard (Main.qml,
      // openWithoutAnimation).
      if (launcher && launcher.closeImmediately !== undefined)
        launcher.closeImmediately();
      else if (launcher)
        launcher.close();
      Qt.callLater(() => {
                     // Main.qml switches to a parked window's workspace before focusing
                     // it; a plain focus there would land on the invisible parking
                     // output. Visible windows take the plain path inside it.
                     const main = pluginApi ? pluginApi.mainInstance : null;
                     const targetId = windowEntry.id;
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
