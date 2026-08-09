# OBS Studio: recording and live streaming with scenes/overlays (FOSS). For devlog
# streams and webcam-overlay recordings; plain fire-and-forget gameplay capture
# stays on the niri stack (desktop/niri/niri-screencapture.nix), which is faster to
# invoke. Wayland capture works out of the box here: it uses the PipeWire screencast
# portal that programs.niri already wires. Plain package: Home Manager offers no
# programs.obs-studio module (checked 08-08-26), so there is no module to prefer.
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
        home.packages = [ pkgs.obs-studio ];
      };
    };
}
