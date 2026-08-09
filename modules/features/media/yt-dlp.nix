# yt-dlp: media downloader CLI for YouTube, Twitter/X, and ~1800 other sites. Grabs the
# split audio/video streams, merges them with its bundled ffmpeg, handles playlists and
# whole channels. Replaces the JDownloader class of tools for media; vlc.nix beside this
# file plays what this fetches. For login-gated content (some Twitter/X posts), pass
# --cookies-from-browser <browser> ad hoc; no credentials live in this config.
#
# Via the programs.yt-dlp HM module (README.md §6.3), which renders settings into
# ~/.config/yt-dlp/config. Format and output template stay at yt-dlp's defaults
# (best quality, "%(title)s [%(id)s].%(ext)s").
#
# Gated on the cli role; reads it via osConfig. See modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.yt-dlp =
    {
      osConfig,
      lib,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.cli {
        programs.yt-dlp = {
          enable = true;
          settings = {
            # Land downloads in ~/Downloads instead of whatever cwd the shell is in.
            paths = "~/Downloads";
            # Write title/uploader/source-URL tags into the media file.
            embed-metadata = true;
            # mtime = download time, not upload date; keeps ~/Downloads recency-sorted.
            mtime = false;
          };
        };
      };
    };
}
