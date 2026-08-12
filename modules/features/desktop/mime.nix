# Default applications for MIME types we care about, pinned system-wide.
#
# Why /etc/xdg rather than Home Manager's xdg.mimeApps: ~/.config/mimeapps.list is a file
# apps rewrite live (Thunderbird and Firefox each append their own handlers there when you
# click "make default"), so owning it would turn it into a read-only symlink and silently
# break those writes (README.md §6.3). The XDG mime-apps spec searches $XDG_CONFIG_HOME
# first and $XDG_CONFIG_DIRS second, so a default declared here applies only to types the
# user file does not mention: policy is pinned and reproducible, the live file stays
# writable, and an explicit "Open With -> Always" still wins. Same escape hatch as
# claude-code's managed-settings.
#
# markdown specifically: a .md file resolves to text/markdown, calibre-ebook-viewer claims
# that type's text/x-markdown alias, and Zed's desktop entry claims only text/plain. Without
# an explicit default the ebook viewer is the sole claimant and wins. Both spellings are
# listed because callers query either the canonical type or the alias.
#
# images specifically: every installed claimant for the image types is an editor or a browser
# (Aseprite, Pinta, GIMP, Krita, satty, Chrome), so with nothing pinned the first entry in
# mimeinfo.cache wins and a double-clicked photo opens in a sprite editor. media/loupe.nix
# supplies the actual viewer and these lines make it the default. The family is listed out
# rather than trusting one entry, because an unpinned type falls back to alphabetical order
# the next time any package adds a MimeType line. image/heic is an alias of image/heif, so
# both spellings are pinned for the same reason markdown lists both. Loupe's remaining types
# (qoi, dds, exr, tga, the portable-anymap set) are deliberately left alone: those are asset
# formats where an editor is the better answer. SVG goes to the viewer because opening one
# is usually a look, not an edit; Inkscape stays one "Open With" away.
#
# audio and video specifically: Audacity's desktop entry claims a dozen playback types
# (mp3, flac, wav, aac, ac3, aiff, wma, mpeg video), and "audacity" sorts before "vlc", so
# a double-clicked song opened a waveform editor. Rather than hand-copy VLC's 113 media
# types, the list is read out of VLC's own desktop entry at build time and every audio/*
# and video/* it claims is pinned to it. That cannot drift from what VLC actually plays,
# which a transcribed list would. Read the result with `cat /etc/xdg/mimeapps.list`.
#
# Only audio/* and video/* are taken. VLC's desktop entry also claims playlist and container
# types (application/ogg, application/x-matroska), stream schemes (rtsp, mms), and
# application/x-cd-image; those are left out so the choice stays live rather than policy.
# VLC still answers for some of them today by being the only claimant (an .iso is one), which
# is a different thing from being pinned: install a rival handler and it competes normally.
# Tracker formats VLC does claim (x-mod, x-it, x-s3m, x-xm) have no other claimant, so
# pinning them changes nothing; furnace keeps audio/x-fur, which VLC does not claim.
#
# inode/directory specifically: Thunar and Filelight both claim it, but Thunar is a NixOS
# module (system profile) while Filelight is a Home Manager package (user profile), and the
# user profile sorts first in XDG_DATA_DIRS. With no default pinned, the first claimant wins,
# so an app handing a folder to the desktop got Filelight's disk-usage sunburst. Filelight is
# still reachable from its own launcher; it just no longer answers for "open this folder".
#
# Gated on the graphical role; reads it via config.my.roles (NixOS class, like thunar.nix).
# See modules/features/profiles/profiles.nix.
{
  flake.modules.nixos.mime =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # Pins written by hand, for types where the choice is a judgment call rather than
      # "whatever this app supports". SVG goes here, not to the VLC block, on purpose.
      handPinned = pkgs.writeText "mimeapps-hand-pinned" ''
        inode/directory=thunar.desktop
        text/markdown=dev.zed.Zed.desktop
        text/x-markdown=dev.zed.Zed.desktop
        image/png=org.gnome.Loupe.desktop
        image/jpeg=org.gnome.Loupe.desktop
        image/gif=org.gnome.Loupe.desktop
        image/webp=org.gnome.Loupe.desktop
        image/tiff=org.gnome.Loupe.desktop
        image/bmp=org.gnome.Loupe.desktop
        image/avif=org.gnome.Loupe.desktop
        image/heif=org.gnome.Loupe.desktop
        image/heic=org.gnome.Loupe.desktop
        image/jxl=org.gnome.Loupe.desktop
        image/svg+xml=org.gnome.Loupe.desktop
      '';

      # The playback block, derived from VLC rather than transcribed. See the header.
      mimeappsList = pkgs.runCommand "mimeapps.list" { } ''
        {
          echo '[Default Applications]'
          cat ${handPinned}
          grep -m1 '^MimeType=' ${pkgs.vlc}/share/applications/vlc.desktop \
            | cut -d= -f2- \
            | tr ';' '\n' \
            | grep -E '^(audio|video)/' \
            | sort -u \
            | sed 's|$|=vlc.desktop|'
        } > $out
      '';
    in
    {
      config = lib.mkIf config.my.roles.graphical {
        environment.etc."xdg/mimeapps.list".source = mimeappsList;
      };
    };
}
