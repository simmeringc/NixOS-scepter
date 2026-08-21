# yt-dlp: media downloader CLI for YouTube, Twitter/X, and ~1800 other sites. Grabs the
# split audio/video streams, merges them with its bundled ffmpeg, handles playlists and
# whole channels. Replaces the JDownloader class of tools for media; vlc.nix beside this
# file plays what this fetches. For login-gated content (some Twitter/X posts), pass
# --cookies-from-browser <browser> ad hoc; no credentials live in this config.
#
# Via the programs.yt-dlp HM module, which renders settings into
# ~/.config/yt-dlp/config. The output template stays at yt-dlp's default
# ("%(title)s [%(id)s].%(ext)s"); the format is sorted to prefer 360p (below).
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
            # Land downloads in ~/inbox instead of whatever cwd the shell is in.
            paths = "~/inbox";
            # Default to 360p. res:360 takes the best format at or below 360p and only
            # climbs higher when a site offers nothing smaller, so it never fails a
            # download. A -S on the command line is prepended to this one rather than
            # replacing it, so the per-call value takes priority; the `yt` shell
            # function in dev/shell/zsh.nix is the front end for that.
            format-sort = "res:360,ext";
            # Container preference when the picked video and audio have to be merged.
            # mp4 first, then webm, with mkv as the terminal fallback because mkv
            # accepts any codec pair and so can never fail. The `ext` term appended to
            # format-sort above does the other half: at whatever resolution won, it
            # prefers mp4/m4a streams (its order is mp4 > mov > webm > flv), so the
            # merge usually has nothing to fall back from. `yt max` resets the sort
            # and drops that preference, but this container order still applies.
            merge-output-format = "mp4/webm/mkv";
            # Write title/uploader/source-URL tags into the media file.
            embed-metadata = true;
            # mtime = download time, not upload date; keeps ~/inbox recency-sorted.
            mtime = false;
          };
        };
      };
    };
}
