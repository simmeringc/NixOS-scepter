# Clipboard-history backend for the niri/Noctalia session (a Maccy equivalent).
#
# The clipboard MANAGER itself is built into Noctalia (the session shell from
# niri-session.nix): a searchable history popup in its launcher, opened over IPC with
# `noctalia-shell ipc call launcher clipboard` (bound to Mod+Shift+C in config.kdl, the
# same chord as Maccy's default on macOS). This file only ships the two CLI backends that
# Noctalia's ClipboardService shells out to; without them the feature is inert and Noctalia
# shows a "cliphist is missing" toast.
#
#   - cliphist:     the history database (the standard wlroots/Wayland clipboard store).
#   - wl-clipboard: provides wl-copy / wl-paste. Noctalia auto-starts the capture watchers
#                   itself ("wl-paste --watch cliphist store" for text and images,
#                   autoWatch=true), so no watcher service of our own is needed here.
#
# Two things stay OUT of Nix on purpose (README.md §6.3, app-managed runtime state):
#   1. Enabling the feature. It is off by default and lives in Noctalia's own settings
#      (~/.config/noctalia/settings.json, appLauncher.enableClipboardHistory), which
#      Noctalia rewrites live. Turn it on once in Noctalia Settings -> Launcher -> Clipboard.
#   2. The history database (cliphist's store under ~/.cache). That is mutable state, like
#      browser history, not config.
#
# Gated on the niri desktop, so it is inert under gnome/plasma (which have their own
# clipboard tooling); the osConfig read uses an `or` default for the standalone Home
# Manager path (README.md §5.4, §6), matching the other niri session modules.
{
  flake.modules.homeManager.niri =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";
    in
    {
      config = lib.mkIf onNiri {
        home.packages = [
          pkgs.cliphist
          pkgs.wl-clipboard
        ];
      };
    };
}
