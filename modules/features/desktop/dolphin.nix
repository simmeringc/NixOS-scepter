# Dolphin is the GUI file manager on niri. There is no programs.dolphin module, so this is
# packages plus supporting daemons (the scaffold thunar.nix used). Thunar is gone: no
# programs.thunar, no thunar package, no tumbler, no file-roller. gvfs stays because GTK
# file pickers and USB still go through it; Dolphin itself uses KIO. Baloo is constrained
# to tags-only indexing with worktrees and caches excluded, so Settings cannot silently
# crawl all of $HOME. Thunar stays out of mime defaults and Mod+E via mime.nix and
# niri/config.kdl, not here.
{
  flake.modules.homeManager.dolphin =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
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
      };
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
