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
# ever been clicked into the GUI now survive a reinstall. Dolphin claims the folder handler
# and Mod+E in mime.nix and niri/config.kdl, not here, and it takes its palette, font and
# icon theme from desktop/qt.nix.
#
# The packages are graphical-role wide, like thunar.nix was, so mime.nix's folder pin always
# has something to point at. Baloo is niri-only: Plasma ships its own kde-baloo.service and
# owns baloofilerc, so running both on a plasma host would be two indexers over one database.
# Thunar never posed that question because nothing else on the machine was XFCE.
{
  flake.modules.homeManager.dolphin =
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
          }

          (lib.mkIf onNiri {
            # Nix-owned for the same reason as kdeglobals in desktop/qt.nix: these were set
            # by hand in the GUI months ago and existed nowhere in the repo, so a reinstall
            # would have lost them silently. The trade is that Dolphin's Settings dialog can
            # no longer persist anything. It costs less than it sounds: per-folder view
            # properties (view mode, sort order, hidden files) live in
            # ~/.local/share/dolphin/view_properties and stay mutable, so what changes day to
            # day still works. Dolphin does not rewrite this file on exit either.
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
