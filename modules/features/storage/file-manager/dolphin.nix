# Lives in storage/file-manager/ rather than desktop/ because the file BROWSER is swappable
# and the concern is not. Dolphin has already replaced Thunar here once.
#
# THE FOLDER IS THE SLOT AND THIS FILE IS ONE CANDIDATE FOR IT. That is the browsers/ shape
# (firefox.nix beside chrome.nix), not a folder wrapping a single file: more than one file
# manager is expected to live here, and when a second arrives it is a new file beside this
# one rather than an edit to it. Everything below that exists only to serve Dolphin - KIO,
# the thumbnailers, ark, Baloo and its systemd unit - is inline in THIS file for that exact
# reason. Nothing about the slot leaks into the folder, so removing this file removes
# Dolphin completely and leaves the next candidate untouched.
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

      # The Places sidebar. SEEDED, NOT PINNED - the one piece of Dolphin config in this
      # file that stays writable, and the exception needs its reason stated because
      # everything around it went the other way.
      #
      # dolphinrc and baloofilerc are pinned because they are set once and then left alone;
      # freezing them costs a Settings dialog nobody opens. Places is the opposite: dragging
      # a folder into the sidebar is ordinary daily use, and a read-only xbel makes Dolphin
      # drop that silently, with no error and no entry. So the repo carries the content but
      # activation only writes it when the file is ABSENT - a fresh install or a reinstall -
      # and never touches it afterwards.
      #
      # The consequence to know: at runtime the live file wins and this string is dead. Edit
      # it here and nothing happens on this machine. The flow runs the other way, live ->
      # repo, via the dolphin-save skill (ai/claude/skills/dolphin-save/), which recaptures
      # this string from the live file after a sidebar change.
      #
      # Captured verbatim, machine-specific parts included: the <separator> UDIs carry this
      # host's block-device UUIDs and the <ID> values are creation timestamps. Both are inert
      # on hardware that does not match - KDE ignores a UDI it cannot resolve - and editing
      # them by hand is a good way to reorder the sidebar by accident.
      placesSeed = pkgs.writeText "user-places.xbel" ''
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE xbel>
        <xbel xmlns:bookmark="http://www.freedesktop.org/standards/desktop-bookmarks" xmlns:kdepriv="http://www.kde.org/kdepriv" xmlns:mime="http://www.freedesktop.org/standards/shared-mime-info">
         <info>
          <metadata owner="http://www.kde.org">
           <kde_places_version>4</kde_places_version>
           <GroupState-Places-IsHidden>false</GroupState-Places-IsHidden>
           <GroupState-Remote-IsHidden>false</GroupState-Remote-IsHidden>
           <GroupState-Devices-IsHidden>false</GroupState-Devices-IsHidden>
           <GroupState-RemovableDevices-IsHidden>false</GroupState-RemovableDevices-IsHidden>
           <GroupState-Tags-IsHidden>false</GroupState-Tags-IsHidden>
           <withRecentlyUsed>true</withRecentlyUsed>
           <GroupState-RecentlySaved-IsHidden>false</GroupState-RecentlySaved-IsHidden>
           <withBaloo>true</withBaloo>
           <GroupState-SearchFor-IsHidden>false</GroupState-SearchFor-IsHidden>
          </metadata>
         </info>
         <bookmark href="file:///home/simmeringc">
          <title>Home</title>
          <info>
           <metadata owner="http://freedesktop.org">
            <bookmark:icon name="user-home"/>
           </metadata>
           <metadata owner="http://www.kde.org">
            <ID>1782036507/0</ID>
            <isSystemItem>true</isSystemItem>
           </metadata>
          </info>
         </bookmark>
         <bookmark href="file:///home/simmeringc/Desktop">
          <title>Desktop</title>
          <info>
           <metadata owner="http://freedesktop.org">
            <bookmark:icon name="user-desktop"/>
           </metadata>
           <metadata owner="http://www.kde.org">
            <ID>1782036507/1</ID>
            <isSystemItem>true</isSystemItem>
            <IsHidden>true</IsHidden>
           </metadata>
          </info>
         </bookmark>
         <bookmark href="file:///home/simmeringc/Documents">
          <title>Documents</title>
          <info>
           <metadata owner="http://freedesktop.org">
            <bookmark:icon name="folder-documents"/>
           </metadata>
           <metadata owner="http://www.kde.org">
            <ID>1782036507/2</ID>
            <isSystemItem>true</isSystemItem>
            <IsHidden>true</IsHidden>
           </metadata>
          </info>
         </bookmark>
         <bookmark href="file:///home/simmeringc/Downloads">
          <title>Downloads</title>
          <info>
           <metadata owner="http://freedesktop.org">
            <bookmark:icon name="folder-downloads"/>
           </metadata>
           <metadata owner="http://www.kde.org">
            <ID>1782036507/3</ID>
            <isSystemItem>true</isSystemItem>
            <IsHidden>true</IsHidden>
           </metadata>
          </info>
         </bookmark>
         <bookmark href="file:///home/simmeringc/Music">
          <title>Music</title>
          <info>
           <metadata owner="http://freedesktop.org">
            <bookmark:icon name="folder-music"/>
           </metadata>
           <metadata owner="http://www.kde.org">
            <ID>1782036507/6</ID>
            <isSystemItem>true</isSystemItem>
            <IsHidden>true</IsHidden>
           </metadata>
          </info>
         </bookmark>
         <bookmark href="file:///home/simmeringc/Pictures">
          <title>Pictures</title>
          <info>
           <metadata owner="http://freedesktop.org">
            <bookmark:icon name="folder-pictures"/>
           </metadata>
           <metadata owner="http://www.kde.org">
            <ID>1782036507/7</ID>
            <isSystemItem>true</isSystemItem>
            <IsHidden>true</IsHidden>
           </metadata>
          </info>
         </bookmark>
         <bookmark href="file:///home/simmeringc/Videos">
          <title>Videos</title>
          <info>
           <metadata owner="http://freedesktop.org">
            <bookmark:icon name="folder-videos"/>
           </metadata>
           <metadata owner="http://www.kde.org">
            <ID>1782036507/8</ID>
            <isSystemItem>true</isSystemItem>
            <IsHidden>true</IsHidden>
           </metadata>
          </info>
         </bookmark>
         <bookmark href="remote:/">
          <title>Network</title>
          <info>
           <metadata owner="http://freedesktop.org">
            <bookmark:icon name="folder-network"/>
           </metadata>
           <metadata owner="http://www.kde.org">
            <ID>1782036507/4</ID>
            <isSystemItem>true</isSystemItem>
           </metadata>
          </info>
         </bookmark>
         <bookmark href="recentlyused:/files">
          <title>Recent Files</title>
          <info>
           <metadata owner="http://freedesktop.org">
            <bookmark:icon name="document-open-recent"/>
           </metadata>
           <metadata owner="http://www.kde.org">
            <ID>1782036507/9</ID>
            <isSystemItem>true</isSystemItem>
           </metadata>
          </info>
         </bookmark>
         <bookmark href="recentlyused:/locations">
          <title>Recent Locations</title>
          <info>
           <metadata owner="http://freedesktop.org">
            <bookmark:icon name="folder-open-recent"/>
           </metadata>
           <metadata owner="http://www.kde.org">
            <ID>1782036507/10</ID>
            <isSystemItem>true</isSystemItem>
           </metadata>
          </info>
         </bookmark>
         <separator>
          <info>
           <metadata owner="http://www.kde.org">
            <UDI>/org/freedesktop/UDisks2/block_devices/nvme0n1p2</UDI>
            <isSystemItem>true</isSystemItem>
            <uuid>180c5487-f2d4-4a7b-b9f3-c4065dd7060c</uuid>
           </metadata>
          </info>
         </separator>
         <separator>
          <info>
           <metadata owner="http://www.kde.org">
            <UDI>/org/freedesktop/UDisks2/block_devices/sda2</UDI>
            <isSystemItem>true</isSystemItem>
            <uuid>487e80187e7ffcc6</uuid>
           </metadata>
          </info>
         </separator>
         <separator>
          <info>
           <metadata owner="http://www.kde.org">
            <UDI>/org/freedesktop/UDisks2/block_devices/nvme1n1p3</UDI>
            <isSystemItem>true</isSystemItem>
            <uuid>805a0bce5a0bbfc0</uuid>
           </metadata>
          </info>
         </separator>
         <separator>
          <info>
           <metadata owner="http://www.kde.org">
            <UDI>/org/freedesktop/UDisks2/block_devices/sdb1</UDI>
            <isSystemItem>true</isSystemItem>
            <uuid>acb8-af12</uuid>
           </metadata>
          </info>
         </separator>
         <separator>
          <info>
           <metadata owner="http://www.kde.org">
            <UDI>/org/freedesktop/UDisks2/block_devices/dm_2d0</UDI>
            <isSystemItem>true</isSystemItem>
            <uuid>da33c43d-0dfe-427f-9a67-21be85f7a972</uuid>
           </metadata>
          </info>
         </separator>
         <bookmark href="file:///home/simmeringc/nixos">
          <title>nixos</title>
          <info>
           <metadata owner="http://freedesktop.org">
            <bookmark:icon name="inode-directory"/>
           </metadata>
           <metadata owner="http://www.kde.org">
            <ID>1787040491/0</ID>
           </metadata>
          </info>
         </bookmark>
         <bookmark href="file:///home/simmeringc/nixos/modules/features">
          <title>features</title>
          <info>
           <metadata owner="http://freedesktop.org">
            <bookmark:icon name="inode-directory"/>
           </metadata>
           <metadata owner="http://www.kde.org">
            <ID>1787040553/1</ID>
           </metadata>
          </info>
         </bookmark>
         <bookmark href="trash:/">
          <title>Trash</title>
          <info>
           <metadata owner="http://freedesktop.org">
            <bookmark:icon name="user-trash"/>
           </metadata>
           <metadata owner="http://www.kde.org">
            <ID>1782036507/5</ID>
            <isSystemItem>true</isSystemItem>
           </metadata>
          </info>
         </bookmark>
        </xbel>
      '';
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
            # .steam, .cargo, .mozilla). The rest of $HOME stays searchable so tags work
            # for general computing files.
            xdg.configFile."baloofilerc".text = ''
              [Basic Settings]
              Indexing-Enabled=true

              [General]
              only basic indexing=true
              index hidden folders=false
              exclude folders[$e]=$HOME/nixos/,$HOME/game_dev/,$HOME/trading/,$HOME/obsidian/,$HOME/.cache/,$HOME/.local/,$HOME/.steam/,$HOME/.cargo/,$HOME/.mozilla/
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
      };
    };
}
