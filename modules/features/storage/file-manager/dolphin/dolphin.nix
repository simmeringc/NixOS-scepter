# Lives in storage/file-manager/ rather than desktop/ because the file BROWSER is swappable
# and the concern is not. Dolphin has already replaced Thunar here once.
#
# file-manager/ IS THE SLOT AND dolphin/ IS ONE CANDIDATE IN IT. More than one file manager
# is expected to live here, and when a second arrives it is a new entry beside this one
# rather than an edit to it. Everything that exists only to serve Dolphin - KIO, the
# thumbnailers, ark, Baloo and its systemd unit, the Places seed, the XDG menu that feeds
# sycoca - is inside dolphin/ for that exact reason. Nothing about the slot leaks up into file-manager/, so deleting
# dolphin/ removes Dolphin completely and leaves the next candidate untouched.
#
# A candidate is a bare .nix until it ships data files, and then it is a folder holding the
# module plus that data. This one crossed that line when the Places sidebar
# arrived as user-places.xbel, so `dolphin.nix` became `dolphin/`. The passwords/ shape
# (bitwarden.nix beside keepassxc.nix) is what the slot looks like from above; a candidate
# is just allowed to be a directory. What must NOT happen is a data file loose in
# file-manager/, which would belong to the slot rather than to one candidate.
#
# The corollary, for whoever adds the second one: anything genuinely shared between file
# managers (the folder MIME pin, the Qt palette) does NOT belong in this folder. Both of
# those already live in desktop/ and are named below.
#
# What deliberately did NOT come: desktop/qt.nix (it themes every Qt app on the machine,
# not this one) and desktop/mime.nix (the folder-handler pin is a desktop-wide association
# table that outlives whichever browser currently claims it). Both are named in the comment
# below, neither is a dependency of Dolphin in the direction that matters, and both are
# exactly the shared-between-candidates case described above.
#
# Its sibling under storage/ is disk-manager/, and the pairing is not filing convenience:
# the Disk Manager's whole restore path is `restic mount` handed to this file manager, per
# the storage-health plan's "a file manager the operator already knows beats any restore UI
# that would get written here". A browsable disk and the thing that browses it are one
# concern; `storage/` is where both of them live.
#
# Dolphin is the GUI file manager on niri. There is no programs.dolphin module, so this is
# packages plus supporting daemons (the scaffold thunar.nix used). Thunar is gone: no
# programs.thunar, no thunar package, no tumbler, no file-roller. gvfs stays because GTK
# file pickers and USB still go through it; Dolphin itself uses KIO. Baloo is constrained
# to tags-only indexing with worktrees and caches excluded, so Settings cannot silently
# crawl all of $HOME. dolphinrc is Nix-owned too, so the handful of settings that had only
# ever been clicked into the GUI now survive a reinstall. The Places sidebar reaches the same
# end by the opposite means: the repo carries its content but activation only seeds it when
# the file is missing, because that one is edited by hand often enough that pinning it would
# break normal use. Dolphin claims the folder handler and Mod+E in mime.nix and
# niri/config.kdl, not here, and it takes its palette, font and icon theme from desktop/qt.nix.
#
# The packages are graphical-role wide, like thunar.nix was, so mime.nix's folder pin always
# has something to point at. Baloo is niri-only: Plasma ships its own kde-baloo.service and
# owns baloofilerc, so running both on a plasma host would be two indexers over one database.
# Thunar never posed that question because nothing else on the machine was XFCE.
{
  flake.modules.homeManager.dolphin =
    {
      config,
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      # The Places sidebar. SEEDED, NOT PINNED - the one piece of Dolphin config here that
      # stays writable, and the exception needs its reason stated because everything around
      # it went the other way.
      #
      # dolphinrc and baloofilerc are pinned because they are set once and then left alone;
      # freezing them costs a Settings dialog nobody opens. Places is the opposite: dragging
      # a folder into the sidebar is ordinary daily use, and a read-only xbel makes Dolphin
      # drop that silently, with no error and no entry. So the repo carries the content but
      # activation only writes it when the file is ABSENT - a fresh install or a reinstall -
      # and never touches it afterwards.
      #
      # The consequence to know: at runtime the live file wins and this one is dead. Edit
      # user-places.xbel here and nothing happens on this machine. The flow runs the other
      # way, live -> repo, via the dolphin-save skill (ai/claude/skills/dolphin-save/), which
      # recopies it from the live file after a sidebar change.
      #
      # Captured verbatim, machine-specific parts included: the <separator> UDIs carry this
      # host's block-device UUIDs and the <ID> values are creation timestamps. Both are inert
      # on hardware that does not match - KDE ignores a UDI it cannot resolve - and editing
      # them by hand is a good way to reorder the sidebar by accident.
      #
      # One entry is hand-written rather than captured: ~/inbox carries a GroupName metadata
      # item, which is what puts it under its own "Places" heading below the built-in section
      # the patch renames to System. That key is not KDE's - places-sections.nix patches kio
      # to read it - and it must stay the last local bookmark in the file or the section opens
      # in the middle of the one above. An unpatched kio ignores it and the entry is an
      # ordinary place.
      placesSeed = pkgs.writeText "user-places.xbel" (
        builtins.replaceStrings [ "@home@" ] [ config.home.homeDirectory ] (
          builtins.readFile ./user-places.xbel
        )
      );
      # Panel set and default view mode; see the dolphinStateSeed comment below.
      stateSeed = ./dolphinstaterc;
      viewSeed = ./view-properties.directory;
    in
    {
      config = lib.mkIf osConfig.my.roles.graphical (
        lib.mkMerge [
          {
            home.packages = with pkgs.kdePackages; [
              dolphin
              kio-extras # trash, network, thumbnails, metadata
              kio-fuse
              ark # archive create/extract; replaces file-roller as the FM backend
              ffmpegthumbs
              kdegraphics-thumbnailers
              baloo # tag index/search
              baloo-widgets # tags in the information panel
              qtsvg
            ];

            # Seed-if-absent, per the placesSeed comment above. Ungated, unlike the pinned
            # config below: those are niri-only because Plasma owns kdeglobals and ships its
            # own baloo, but nothing contends for user-places.xbel - Plasma's Dolphin reads
            # the very same path, so a Plasma host wants this sidebar too.
            #
            # Absolute path from config.home.homeDirectory rather than $HOME: activation
            # scripts run under `set -u` and an unset HOME aborts the whole switch.
            home.activation.dolphinPlacesSeed = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
              places="${config.home.homeDirectory}/.local/share/user-places.xbel"
              if [ ! -e "$places" ]; then
                ${pkgs.coreutils}/bin/mkdir -p "$(${pkgs.coreutils}/bin/dirname "$places")"
                ${pkgs.coreutils}/bin/install -m 0644 ${placesSeed} "$places"
              fi
            '';

            # Window state and the default view, seeded the same way, for the same reason,
            # and with one more: the pinned dolphinrc says Version=202, and Dolphin hides
            # the Folders, Information and Terminal panels only on a first run (version
            # below 200). A fresh home therefore opens with every panel visible, and with
            # no Konsole the Terminal one is a permanent error strip. The state file
            # (panel visibility, window geometry) lives at ~/.local/state and the default
            # view mode (Details, previews off; the closest Dolphin gets to a plain list) in
            # the global view properties. Both are Dolphin-written after this, so both are
            # seeds, never pins. Recapture with the dolphin-save skill.
            home.activation.dolphinStateSeed = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
              state="${config.home.homeDirectory}/.local/state/dolphinstaterc"
              if [ ! -e "$state" ]; then
                ${pkgs.coreutils}/bin/mkdir -p "$(${pkgs.coreutils}/bin/dirname "$state")"
                ${pkgs.coreutils}/bin/install -m 0600 ${stateSeed} "$state"
              fi
              view="${config.home.homeDirectory}/.local/share/dolphin/view_properties/global/.directory"
              if [ ! -e "$view" ]; then
                ${pkgs.coreutils}/bin/mkdir -p "$(${pkgs.coreutils}/bin/dirname "$view")"
                ${pkgs.coreutils}/bin/install -m 0644 ${viewSeed} "$view"
              fi
            '';

            # Sycoca cannot see change on NixOS. KService caches its application database
            # per environment (the cache name hashes the XDG dir lists) and invalidates by
            # comparing recorded mtimes, but every input here is a store path whose mtime
            # is epoch 1: a repin in desktop/mime.nix lands in a new store path the old
            # cache never rechecks, and a newly installed app appears under the stable
            # profile paths, so neither the hash nor an mtime moves and Dolphin answers
            # from the old database indefinitely. Flushing at every switch is the right
            # primitive: KService rebuilds client-side on the next launch, under the env
            # the app actually runs with. Running kbuildsycoca6 from activation instead
            # would key the cache under activation's env, and Dolphin would never read it.
            home.activation.ksycocaFlush = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
              ${pkgs.coreutils}/bin/rm -f "${config.home.homeDirectory}/.cache/"ksycoca6_*
            '';
          }

          (lib.mkIf onNiri {
            # Nix-owned for the same reason as kdeglobals in desktop/qt.nix: these were set
            # by hand in the GUI months ago and existed nowhere in the repo, so a reinstall
            # would have lost them silently. The trade is that Dolphin's Settings dialog can
            # no longer persist anything. It costs less than it sounds: per-folder view
            # properties (view mode, sort order, hidden files) live in
            # ~/.local/share/dolphin/view_properties and the Places sidebar lives in
            # user-places.xbel, both mutable, so what changes day to day still works. Dolphin
            # does not rewrite this file on exit either.
            #
            # Version is Dolphin's own migration marker, kept so kconf_update does not re-run
            # migrations over an already-migrated config. ViewPropsTimestamp is deliberately
            # absent: it is runtime bookkeeping, not a setting. [UiSettings] ColorScheme is
            # absent too. It named BreezeDark.colors, which nothing on this host installs, so
            # it had been resolving to nothing; verified by capture that dropping it changes
            # no pixels. The palette comes from kdeglobals.
            xdg.configFile."dolphinrc".text = ''
              [General]
              Version=202

              [KFileDialog Settings]
              Places Icons Auto-resize=false
              Places Icons Static Size=22

              [MainWindow]
              MenuBar=Disabled
            '';

            # Nix-owned so Dolphin Settings cannot silently index all of $HOME.
            # Content indexing off (filenames + tags only). Excludes: worktrees (nixos,
            # game_dev/godot, trading), the obsidian vault, and caches (.cache, .local,
            # .steam, .cargo). The rest of $HOME stays searchable so tags work for general
            # computing files.
            xdg.configFile."baloofilerc".text = ''
              [Basic Settings]
              Indexing-Enabled=true

              [General]
              only basic indexing=true
              index hidden folders=false
              exclude folders[$e]=$HOME/nixos/,$HOME/game_dev/,$HOME/trading/,$HOME/obsidian/,$HOME/.cache/,$HOME/.local/,$HOME/.steam/,$HOME/.cargo/
            '';

            # Packaged kde-baloo.service needs kde-systemd-start-condition (Plasma). The
            # autostart desktop is OnlyShowIn=KDE;GNOME;Unity;XFCE and X-systemd-skip=true,
            # so neither fires on niri. Same baloo_file binary, bound to the session.
            systemd.user.services.kde-baloo = {
              Unit = {
                Description = "Baloo File Indexer Daemon";
                PartOf = [ "graphical-session.target" ];
                After = [ "graphical-session.target" ];
              };
              Service = {
                ExecStart = "${pkgs.kdePackages.baloo}/libexec/kf6/baloo_file";
                BusName = "org.kde.baloo";
                Slice = "background.slice";
              };
              Install.WantedBy = [ "graphical-session.target" ];
            };
          })
        ]
      );
    };

  flake.modules.nixos.dolphin =
    { config, lib, ... }:
    {
      config = lib.mkIf config.my.roles.graphical {
        # GTK file pickers and USB still go through gvfs; Dolphin itself uses KIO.
        services.gvfs.enable = true;

        # KService only learns applications through the XDG menu: kbuildsycoca6 walks
        # ${XDG_MENU_PREFIX}applications.menu and registers exactly the desktop entries
        # it reaches. Plasma ships plasma-applications.menu; niri ships no menu at all,
        # so sycoca was built with zero applications and every default pinned in
        # desktop/mime.nix resolved to no service - GIO honored the pins, Dolphin could
        # not. The menu here is the minimal one that includes everything, because only
        # enumeration matters: association order comes from mimeapps.list, and nothing
        # on this desktop renders an application menu from it.
        environment.etc."xdg/menus/applications.menu".source = ./applications.menu;
      };
    };
}
