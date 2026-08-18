// Launcher provider: the window switcher scoped to the CURRENT desktop. Mirrors
// Noctalia's built-in WindowsProvider (">win"), but skips every window whose workspace
// is parked on the hidden output, so the switcher only offers windows you can actually
// see from this desktop. The global list stays reachable by typing ">win" in the
// launcher. Trigger: ">dwin" (Main.qml's windowSwitcher IPC opens the launcher
// pre-filled). handleSearch is on, so PLAIN launcher searches also surface scoped
// windows; the built-in provider's global rows are turned off by the enable oneshot
// (appLauncher.enableWindowsSearch = false in Noctalia settings), which would
// otherwise duplicate and leak hidden-desktop windows into every search.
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
    return searchText.startsWith(">dwin");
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
    if (trimmed.startsWith(">dwin")) {
      searchTerm = trimmed.substring(5).trim();
    } else {
      // Plain launcher search (handleSearch): same rule as the built-in provider,
      // at least two characters before window rows appear.
      if (trimmed.length < 2)
        return [];
      searchTerm = trimmed;
    }

    const parked = parkedWorkspaceIds();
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
    } else if (!trimmed.startsWith(">dwin")) {
      return [];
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
                           "onActivate": createActivateHandler(entry)
                         });
    }
    return launcherItems;
  }

  function createActivateHandler(windowEntry) {
    return function () {
      if (launcher)
        launcher.close();
      Qt.callLater(() => {
                     for (var i = 0; i < CompositorService.windows.count; i++) {
                       const win = CompositorService.windows.get(i);
                       if (win.id === windowEntry.id) {
                         CompositorService.focusWindow(win);
                         break;
                       }
                     }
                   });
    };
  }
}
