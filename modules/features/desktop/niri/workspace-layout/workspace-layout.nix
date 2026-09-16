# Workspace layout manager: see how the niri scrolling layout is actually arranged,
# rearrange it directly (drag workspaces, lanes and windows in the window; the
# workspaces plugin owns every bookkeeping mutation and renumbers so position stays the
# label), and put a saved arrangement back. Three jobs over one data plane, in
# increasing order of how much they run on their own:
#
#   - named presets, saved and restored by hand (`wslayout capture`/`restore`)
#   - the session, snapshotted on a timer and put back at login, so a reboot costs
#     nothing but the time the applications take to start
#   - the reopen stack, so Mod+Shift+T brings back the window just closed
#
# THE SNAPSHOT AND ITS RESTORE ARE OFF (my.desktop.niri.sessionRecovery.enable,
# default false). The first real reboot restored a session that was not worth having:
# terminals came back as empty shells because a ghostty serving several windows cannot
# describe any one of them, and a hidden workspace's grid came back squeezed because its lane
# was measured while parked on the 682x512 virtual output. Neither is a bug in the units;
# both come from inferring a workspace's intended shape by observing it at an arbitrary
# moment. subsystems/recovery/2026-08-16_session-recovery-plan.md.
#
# THE REOPEN STACK IS ON, under its own gate
# (my.desktop.niri.reopenClosed.enable): its plan's R7 called the presets and the reopen
# stack the two pieces worth keeping, and none of the snapshot's defects touch it — the
# tracker records a window the moment it closes, from a live /proc, never from a parked
# measurement. The chord is Mod+Shift+T, which reaches niri only because xremap
# deliberately does not rewrite Super+Shift+T (input/mac-keys.nix item 5).
# Session-shape recovery
# is the niri-desktops plugin's scaffold restore, not this module:
# subsystems/recovery/2026-08-18_desktop-scaffold-restore.md.
#
# The manual half stays on and is what the redesign builds from: the wslayout CLI, the
# app, the workspace entry, and the preset directory. Capture and restore by hand work
# exactly as before; nothing runs on its own.
#
# All three share one capture format and one restore path; the last two are the same
# machinery pointed at state instead of at the repo. What comes back is every window on
# the right lane of the right workspace, in the right column, at the right size, started
# by the command that made it, with terminals in the directory they were in. What was
# INSIDE a window is the application's own business: Wayland has no session-management
# protocol, so no compositor can ask a client to serialise itself, and any tool claiming
# otherwise is really just relaunching things.
#
# Three pieces over one data plane:
#   - wslayout (wslayout.sh), the CLI. Builds the layout model from niri's IPC and
#     owns capture/restore. The window is a view of `wslayout show --json`, so what it
#     draws and what a terminal prints can never disagree.
#   - the face, the Workspaces section of System Settings (desktop/system-settings/):
#     a sidebar of workspaces — one entry each, entries are drop targets — with
#     proportionally drawn, directly rearrangeable strips, plus preset management
#     with previews. `wslayout gui` lands there.
#
# STILL NOT THE MINI-MAP: a surface that DRAWS the focused lane on the bar is
# rejected on request. The layout is a thing you open deliberately and close when
# you are done, not ambient status worth a permanent picture.
#
# Why niri's IPC rather than Noctalia's CompositorService: only niri reports
# layout.pos_in_scrolling_layout, and the column/row grid is the entire subject.
#
# Restore is a heuristic and says so: windows are matched to the preset by app_id and
# title, missing ones are respawned from the argv captured off /proc while the process
# was alive, and anything unmatched is reported rather than faked. It restores the
# ARRANGEMENT, not application state.
#
# Packaging mirrors security-manager/: the CLI is a writeShellApplication; shell
# edits go live without a rebuild.
#
# Gated to niri and merged into flake.modules.homeManager.niri, the same call
# backup-status makes: the tool itself is part of the niri workspace rather than a feature
# to turn on, so the CLI, app, workspace entry and presets carry no option and follow
# the environment. Only the three units that run on their own take one, because a thing
# that acts while nobody is watching needs a switch a host can find. The osConfig reads
# use an `or` default for the standalone Home Manager path.
{
  # Declared in the NixOS class and set by the host, the same shape srgbClamp uses, so the
  # off state is one readable line in modules/hosts/nixos-scepter.nix rather than a deletion nobody
  # can find later. Home Manager reads it through osConfig below.
  flake.modules.nixos.desktop =
    { lib, ... }:
    {
      options.my.desktop.niri.sessionRecovery.enable = lib.mkEnableOption ''
        the snapshot half of the workspace layout tool: the two-minute session snapshot and
        the login restore. Off leaves the wslayout CLI, app and presets entirely alone
      '';

      options.my.desktop.niri.reopenClosed.enable = lib.mkEnableOption ''
        the closed-window tracker behind Mod+Shift+T (wslayout undo). Independent of
        sessionRecovery, which also runs the tracker; reopening the last closed window
        needs nothing from the snapshot
      '';
    };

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

      # `or false` for the standalone Home Manager path, where there is no osConfig to read
      # and the automatic half should never come up on its own.
      recoveryOn = osConfig.my.desktop.niri.sessionRecovery.enable or false;
      reopenOn = osConfig.my.desktop.niri.reopenClosed.enable or false;

      featureSrc = "${config.home.homeDirectory}/nixos/modules/features/desktop/niri/workspace-layout";
      presetsSrc = "${featureSrc}/presets";

      wslayout = pkgs.writeShellApplication {
        name = "wslayout";
        runtimeInputs = [
          pkgs.niri # the entire data plane: niri msg --json / niri msg action
          pkgs.jq
          pkgs.coreutils # date, seq, mktemp, basename, tr, uname, sleep
          pkgs.util-linux # column, for `wslayout list`
          pkgs.gnugrep # StartupWMClass lookup in .desktop files
          pkgs.quickshell # qs, whose instance registry `wslayout barstate` asks for liveness
        ];
        text = builtins.readFile ./wslayout.sh;
      };

    in
    {
      config = lib.mkIf onNiri {
        home.packages = [ wslayout ];

        # Saved presets are AUTHORED CONFIG, not app state, so they
        # live in the repo and `wslayout capture` writes straight into the working
        # tree through this symlink. Same convention as claude/skills/: version
        # controlled, backed up with the flake, transportable to another host, and
        # still live (saving a preset needs no rebuild).
        #
        # The bucket call is deliberate. A preset is something you sit down and
        # author, name, and want back later, which is the description of
        # authored config almost word for word. Left in ~/.local/state it would be
        # covered by nothing at all today, since restic is still scaffolded off.
        #
        # Portability has a real limit, stated here so it is not oversold: a preset
        # records output names, lane names, and pixel sizes from the machine that
        # captured it, so it travels as a FILE but only means something on a machine
        # with comparable displays and applications. `wslayout restore` warns when the
        # preset's host is not this one rather than pretending.
        home.file.".local/state/wslayout/presets".source = config.lib.file.mkOutOfStoreSymlink presetsSrc;

        # The units gate on sessionRecovery/reopenClosed individually, so mkMerge
        # rather than a single assignment.
        systemd.user.services = lib.mkMerge [

          # The units that make the layout survive a reboot and a misclick. Services
          # rather than niri spawn-at-startup, for the reason niri-session.nix gives: a
          # spawn that dies leaves no logs and no way back.
          #
          # The tracker takes either gate. reopenClosed is its own feature and only
          # needs the tracker; sessionRecovery keeps implying it so that option still
          # means what it always did (all three units). The snapshot itself owes the
          # tracker nothing — capture reads /proc live — which is what makes this split
          # safe where the old "all three or none" comment said it was not.
          (lib.mkIf (recoveryOn || reopenOn) {
            # Watches for closing windows so Mod+Shift+T has something to reopen. Must be
            # running BEFORE anything closes, which is why it is a service and not
            # something the keybind starts on demand: by then the window is gone and so is
            # everything that described it.
            wslayout-track = {
              Unit = {
                Description = "Remember closed windows so they can be reopened";
                PartOf = [ "graphical-session.target" ];
                # graphical-session.target is reached by EVERY desktop, not just this one, so a
                # unit wanted by it starts under any of them. niri is the only desktop installed
                # as of 2026-08-27, which makes this defensive rather than load-bearing today --
                # it stopped being load-bearing when Plasma was removed, and it earned its place
                # while Plasma was here: the whole niri stack came up over Plasma's panel.
                # Kept because the failure it prevents is silent and the cost is one line.
                ConditionEnvironment = "XDG_CURRENT_DESKTOP=niri";
                # Belt and braces, because the condition alone is not sound: it reads the
                # systemd USER MANAGER environment, and that manager outlives the session. If a
                # different desktop fails to overwrite XDG_CURRENT_DESKTOP the stale "niri" is
                # still there and the condition passes. Requisite checks live state instead --
                # it fails the unit when niri.service is not ALREADY active and, unlike
                # Requires, never starts it. niri.service is Before=graphical-session.target, so
                # it is always active by the time these run in a real niri session.
                Requisite = [ "niri.service" ];
                After = [ "graphical-session.target" ];
                # niri disconnects event-stream readers it deems slow (measured: three
                # kicks in one evening under TV-hotplug load), and each kick is a tracker
                # exit. The default 5-in-10s start limit turned kick number five into a
                # tracker that stayed dead for the session, which silently disables
                # reopen. A watcher whose input can be severed at any time must always
                # come back.
                StartLimitIntervalSec = 0;
              };
              Install.WantedBy = [ "graphical-session.target" ];
              Service = {
                ExecStart = "${wslayout}/bin/wslayout track";
                Restart = "always";
                RestartSec = 2;
              };
            };
          })

          (lib.mkIf recoveryOn {
            # Snapshots every workspace. Driven by the timer below rather than by logout: a
            # user service at logout races niri going away, and a snapshot taken after the
            # compositor stops answering IPC is worth nothing. Polling is the reliable
            # half of that trade, and at 0.24s per capture it costs nothing to poll often.
            wslayout-session-save = {
              Unit = {
                Description = "Snapshot the niri session layout";
                PartOf = [ "graphical-session.target" ];
                # graphical-session.target is reached by EVERY desktop, not just this one, so a
                # unit wanted by it starts under any of them. niri is the only desktop installed
                # as of 2026-08-27, which makes this defensive rather than load-bearing today --
                # it stopped being load-bearing when Plasma was removed, and it earned its place
                # while Plasma was here: the whole niri stack came up over Plasma's panel.
                # Kept because the failure it prevents is silent and the cost is one line.
                ConditionEnvironment = "XDG_CURRENT_DESKTOP=niri";
                # Belt and braces, because the condition alone is not sound: it reads the
                # systemd USER MANAGER environment, and that manager outlives the session. If a
                # different desktop fails to overwrite XDG_CURRENT_DESKTOP the stale "niri" is
                # still there and the condition passes. Requisite checks live state instead --
                # it fails the unit when niri.service is not ALREADY active and, unlike
                # Requires, never starts it. niri.service is Before=graphical-session.target, so
                # it is always active by the time these run in a real niri session.
                Requisite = [ "niri.service" ];
                After = [ "graphical-session.target" ];
              };
              Service = {
                Type = "oneshot";
                ExecStart = "${wslayout}/bin/wslayout session save";
              };
            };

            # Puts the snapshot back at login. Ordered after Noctalia because the workspaces
            # plugin lives in it and recreates the desk:<label> anchors; the command waits
            # for those anchors itself, so this ordering only saves it some waiting.
            wslayout-session-restore = {
              Unit = {
                Description = "Restore the niri session layout from the last snapshot";
                PartOf = [ "graphical-session.target" ];
                # graphical-session.target is reached by EVERY desktop, not just this one, so a
                # unit wanted by it starts under any of them. niri is the only desktop installed
                # as of 2026-08-27, which makes this defensive rather than load-bearing today --
                # it stopped being load-bearing when Plasma was removed, and it earned its place
                # while Plasma was here: the whole niri stack came up over Plasma's panel.
                # Kept because the failure it prevents is silent and the cost is one line.
                ConditionEnvironment = "XDG_CURRENT_DESKTOP=niri";
                # Belt and braces, because the condition alone is not sound: it reads the
                # systemd USER MANAGER environment, and that manager outlives the session. If a
                # different desktop fails to overwrite XDG_CURRENT_DESKTOP the stale "niri" is
                # still there and the condition passes. Requisite checks live state instead --
                # it fails the unit when niri.service is not ALREADY active and, unlike
                # Requires, never starts it. niri.service is Before=graphical-session.target, so
                # it is always active by the time these run in a real niri session.
                Requisite = [ "niri.service" ];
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
          })
        ];

        systemd.user.timers.wslayout-session-save = lib.mkIf recoveryOn {
          Unit = {
            Description = "Snapshot the niri session layout every two minutes";
            PartOf = [ "graphical-session.target" ];
            # graphical-session.target is reached by EVERY desktop, not just this one, so a
            # unit wanted by it starts under any of them. niri is the only desktop installed
            # as of 2026-08-27, which makes this defensive rather than load-bearing today --
            # it stopped being load-bearing when Plasma was removed, and it earned its place
            # while Plasma was here: the whole niri stack came up over Plasma's panel.
            # Kept because the failure it prevents is silent and the cost is one line.
            ConditionEnvironment = "XDG_CURRENT_DESKTOP=niri";
            # Belt and braces, because the condition alone is not sound: it reads the
            # systemd USER MANAGER environment, and that manager outlives the session. If a
            # different desktop fails to overwrite XDG_CURRENT_DESKTOP the stale "niri" is
            # still there and the condition passes. Requisite checks live state instead --
            # it fails the unit when niri.service is not ALREADY active and, unlike
            # Requires, never starts it. niri.service is Before=graphical-session.target, so
            # it is always active by the time these run in a real niri session.
            Requisite = [ "niri.service" ];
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
