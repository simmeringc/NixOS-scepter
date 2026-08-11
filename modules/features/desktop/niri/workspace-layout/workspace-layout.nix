# Workspace layout observer: see how the niri scrolling layout is actually arranged,
# and put a saved arrangement back.
#
# Two pieces over one data plane:
#   - wslayout (wslayout.sh), the CLI. Builds the layout model from niri's IPC and
#     owns capture/restore. The window is a view of `wslayout show --json`, so what it
#     draws and what a terminal prints can never disagree.
#   - console/, a standalone Quickshell window (`wslayout gui` or the desktop entry):
#     the full map, proportionally drawn, plus preset management.
#
# DELIBERATELY NOT a bar widget. An earlier cut shipped a Noctalia plugin with a live
# mini-map of the focused lane; it was dropped on request. This is a tool you open when
# you want it and close when you are done, not ambient status, so it earns a window and
# a desktop entry and nothing on the bar. Closing the window ends the process
# (console/shell.qml explains why that needs saying out loud) — nothing lingers between
# uses.
#
# Why niri's IPC rather than Noctalia's CompositorService: only niri reports
# layout.pos_in_scrolling_layout, and the column/row grid is the entire subject.
#
# Restore is a heuristic and says so: windows are matched to the preset by app_id and
# title, missing ones are respawned from the argv captured off /proc while the process
# was alive, and anything unmatched is reported rather than faked. It restores the
# ARRANGEMENT, not application state.
#
# Packaging mirrors airlock/: the CLI is a writeShellApplication and the console is a
# whole-dir out-of-store symlink (nothing writes into a quickshell config dir, so
# per-file links would buy nothing; README.md §6.3). QML and shell edits go live
# without a rebuild.
#
# Gated to niri, merged into flake.modules.homeManager.niri with no option of its own,
# the same call backup-status makes: it is part of the niri desktop rather than a
# feature to turn on. The osConfig read uses an `or` default for the standalone Home
# Manager path (README.md §5.4).
{
  flake.modules.homeManager.niri =
    {
      osConfig,
      config,
      pkgs,
      lib,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      featureSrc = "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/workspace-layout";
      consoleSrc = "${featureSrc}/console";
      presetsSrc = "${featureSrc}/presets";

      wslayout = pkgs.writeShellApplication {
        name = "wslayout";
        runtimeInputs = [
          pkgs.niri # the entire data plane: niri msg --json / niri msg action
          pkgs.jq
          pkgs.coreutils # date, seq, mktemp, basename, tr, uname, sleep
          pkgs.util-linux # column, for `wslayout list`
          pkgs.gnugrep # StartupWMClass lookup in .desktop files
          pkgs.quickshell # qs, for `wslayout gui`
        ];
        text = builtins.readFile ./wslayout.sh;
      };
    in
    {
      config = lib.mkIf onNiri {
        home.packages = [
          wslayout
          pkgs.quickshell # `qs`, which `wslayout gui` execs
        ];

        # The console. Whole-dir out-of-store symlink: nothing writes into a quickshell
        # config dir, so per-file links would buy nothing (the per-FILE rule exists for
        # Noctalia plugin dirs, which this is not). QML edits go live on next launch,
        # no rebuild.
        xdg.configFile."quickshell/wslayout-console".source =
          config.lib.file.mkOutOfStoreSymlink consoleSrc;

        # Saved presets are AUTHORED CONFIG, not app state (README.md §6.3), so they
        # live in the repo and `wslayout capture` writes straight into the working
        # tree through this symlink. Same convention as claude/skills/: version
        # controlled, backed up with the flake, transportable to another host, and
        # still live (saving a preset needs no rebuild).
        #
        # The bucket call is deliberate. A preset is something you sit down and
        # author, name, and want back later, which is the §6.3 description of
        # authored config almost word for word. Left in ~/.local/state it would be
        # covered by nothing at all today, since restic is still scaffolded off.
        #
        # Portability has a real limit, stated here so it is not oversold: a preset
        # records output names, lane names, and pixel sizes from the machine that
        # captured it, so it travels as a FILE but only means something on a machine
        # with comparable displays and applications. `wslayout restore` warns when the
        # preset's host is not this one rather than pretending.
        home.file.".local/state/wslayout/presets".source =
          config.lib.file.mkOutOfStoreSymlink presetsSrc;

        xdg.desktopEntries.wslayout = {
          name = "Workspace Layout";
          genericName = "Layout observer";
          comment = "See how the niri workspace layout is arranged; save and restore arrangements";
          exec = "wslayout gui";
          terminal = false;
          categories = [
            "System"
            "Utility"
          ];
        };

      };
    };
}
