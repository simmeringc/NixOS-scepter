# DaVinci Resolve: professional video editor (edit, color, Fusion, Fairlight).
# Deliberate pick over Kdenlive: the pro tool, and this host's NVIDIA GPU (CUDA)
# is exactly the hardware it wants. Unfree and not binary-cached: the build
# fetches the multi-GiB installer from Blackmagic and repacks it locally, so the
# first rebuild is slow.
#
# Landmine (free tier on Linux): no H.264/H.265 or AAC import/export, which is
# exactly what the capture stack records (desktop/niri/niri-screencapture.nix).
# Workflow: transcode in (ffmpeg -i clip.mp4 -c:v dnxhd_variant -c:a pcm_s16le
# clip.mov), edit, export DNxHR/ProRes, transcode out to H.264 for upload.
# ffmpeg ships in this file as the required companion for that round-trip
# (README.md §6.2: parts used together, not an independent tool). If a Studio
# license is ever bought, swap the package to pkgs.davinci-resolve-studio and
# the codec limits (and this ffmpeg shim's necessity) go away.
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
        home.packages = [
          pkgs.davinci-resolve
          pkgs.ffmpeg # transcode shim for the free tier's codec gaps (header above)
        ];
      };
    };
}
