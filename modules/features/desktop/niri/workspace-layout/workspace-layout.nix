# Workspace layout observer: see how the niri scrolling layout is actually arranged,
# and put a saved arrangement back. Three jobs over one data plane, in increasing order
# of how much they run on their own:
#
#   - named presets, saved and restored by hand (`wslayout capture`/`restore`)
#   - the session, snapshotted on a timer and put back at login, so a reboot costs
#     nothing but the time the applications take to start
#   - the reopen stack, so Mod+Shift+T brings back the window just closed
#
# All three share one capture format and one restore path; the last two are the same
# machinery pointed at state instead of at the repo. What comes back is every window on
# the right lane of the right desktop, in the right column, at the right size, started
# by the command that made it, with terminals in the directory they were in. What was
# INSIDE a window is the application's own business: Wayland has no session-management
# protocol, so no compositor can ask a client to serialise itself, and any tool claiming
# otherwise is really just relaunching things.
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

        # The three units that make the layout survive a reboot and a misclick. Services
        # rather than niri spawn-at-startup, for the reason niri-session.nix gives: a
        # spawn that dies leaves no logs and no way back.
        systemd.user.services = {
          # Watches for closing windows so Mod+Shift+T has something to reopen. Must be
          # running BEFORE anything closes, which is why it is a service and not
          # something the keybind starts on demand: by then the window is gone and so is
          # everything that described it.
          wslayout-track = {
            Unit = {
              Description = "Remember closed windows so they can be reopened";
              PartOf = [ "graphical-session.target" ];
              After = [ "graphical-session.target" ];
            };
            Install.WantedBy = [ "graphical-session.target" ];
            Service = {
              ExecStart = "${wslayout}/bin/wslayout track";
              Restart = "on-failure";
              RestartSec = 2;
            };
          };

          # Snapshots every desktop. Driven by the timer below rather than by logout: a
          # user service at logout races niri going away, and a snapshot taken after the
          # compositor stops answering IPC is worth nothing. Polling is the reliable
          # half of that trade, and at 0.24s per capture it costs nothing to poll often.
          wslayout-session-save = {
            Unit = {
              Description = "Snapshot the niri session layout";
              PartOf = [ "graphical-session.target" ];
              After = [ "graphical-session.target" ];
            };
            Service = {
              Type = "oneshot";
              ExecStart = "${wslayout}/bin/wslayout session save";
            };
          };

          # Puts the snapshot back at login. Ordered after Noctalia because the desktops
          # plugin lives in it and recreates the desk:<label> anchors; the command waits
          # for those anchors itself, so this ordering only saves it some waiting.
          wslayout-session-restore = {
            Unit = {
              Description = "Restore the niri session layout from the last snapshot";
              PartOf = [ "graphical-session.target" ];
              After = [
                "graphical-session.target"
                "noctalia-shell.service"
              ];
            };
            Install.WantedBy = [ "graphical-session.target" ];
            Service = {
              Type = "oneshot";
              ExecStart = "${wslayout}/bin/wslayout session restore";
            };
          };
        };

        systemd.user.timers.wslayout-session-save = {
          Unit = {
            Description = "Snapshot the niri session layout every two minutes";
            PartOf = [ "graphical-session.target" ];
          };
          # Wanted by the graphical session, not by timers.target: a snapshot needs niri
          # answering IPC, so on a plain console login the timer should not exist at all
          # rather than fail every two minutes.
          Install.WantedBy = [ "graphical-session.target" ];
          Timer = {
            # The first save waits for the restore to have finished, or the snapshot of a
            # half-restored session would overwrite the good one it is being restored
            # from. Two minutes between saves bounds what a crash can cost to two
            # minutes of rearranging.
            OnActiveSec = "3min";
            OnUnitActiveSec = "2min";
          };
        };
      };
    };
}
