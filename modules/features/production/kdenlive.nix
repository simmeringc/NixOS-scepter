# Kdenlive: video editor (FOSS, KDE/MLT). Best-in-class pick on Linux: DaVinci
# Resolve is stronger on paper but its free Linux tier lacks H.264/AAC support,
# forcing transcode round-trips, so Kdenlive wins as the default. Qt app, runs
# native Wayland under niri. Lives under kdePackages but pulls no KDE session in;
# the capture side (gpu-screen-recorder, kooha) is desktop/niri/niri-screencapture.nix.
{
  flake.modules.homeManager.production =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf (osConfig.my.production.enable or false) {
        home.packages = [ pkgs.kdePackages.kdenlive ];
      };
    };
}
