# Default applications for MIME types we care about, pinned system-wide.
#
# Why /etc/xdg rather than Home Manager's xdg.mimeApps: ~/.config/mimeapps.list is a file
# apps rewrite live (Thunderbird and Chrome each append their own handlers there when you
# click "make default"), so owning it would turn it into a read-only symlink and silently
# break those writes. The XDG mime-apps spec searches $XDG_CONFIG_HOME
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
# documents specifically: Calibre's desktop entries claim PDF, plain text, ODT and DOCX, and
# "calibre-ebook-edit" and "calibre-ebook-viewer" sort ahead of every rival, so a .docx opened
# Calibre's e-book *editor* and every .nix file in this repo opened its e-book viewer. PDF now
# goes to media/papers.nix, the office formats to LibreOffice, and e-books to Calibre's viewer
# rather than its editor. The office types LibreOffice already answered for (xlsx, ods, pptx,
# rtf, csv) are pinned too: they were winning on alphabetical luck, not policy.
#
# source code specifically: Zed's desktop entry claims text/plain and nothing else, so every
# other code type had no handler at all and double-clicking a .json or a .py did nothing. The
# list is curated, not exhaustive: these are the types worth a double-click. A pin works even
# though Zed's desktop file does not declare the type, because the default is resolved from
# this file rather than from the app's MimeType line. Left out on purpose: .tscn
# (application/x-godot-scene), since opening a Godot scene outside its project is a Godot
# decision rather than a text editor's, and application/x-desktop, since a .desktop file is
# closer to something you run than something you edit.
#
# KDE resolution has one more stage: GIO reads this file directly, but KService (Dolphin,
# Ark) answers from the sycoca database, which only contains applications enumerated by
# /etc/xdg/menus/applications.menu. That menu ships from storage/file-manager/dolphin/;
# without it every pin here resolves to no service and Dolphin ignores the whole table.
#
# Font types are handled but absent below: desktop/font-viewer.nix is their only claimant, so
# there is nothing to outrank. Archives: Ark from desktop/dolphin.nix is the archive manager;
# with file-roller gone, Ark is likely the only claimant, so no pin unless a rival appears.
# A pin only earns its line where something would otherwise win by sorting first.
#
# inode/directory specifically: Filelight (HM) still sorts in the user profile and would steal
# folders without a pin; Dolphin is also HM so the pin is what makes "open this folder" Dolphin
# rather than Filelight. Same landmine as before, new winner. Filelight is still reachable from
# its own launcher; it just no longer answers for "open this folder".
#
# web specifically: Chrome is the browser, and since 2026-08-23 the only one (Firefox was
# removed; see subsystems/browsers/2026-08-23_chrome-only.md). Chrome is therefore the sole
# claimant for http, https and text/html today, which is exactly the condition under which the
# note above says a pin earns nothing -- and it is pinned anyway, because the claimant set is
# the thing that changes. Any Electron app, any second browser tried for an afternoon, ships a
# desktop entry claiming these types, and an unpinned type falls back to whatever sorts first
# the next time one lands. This block is what makes "the browser is Chrome" survive that.
#
# The list runs wider than Chrome's own MimeType line: the x-extension-* spellings are Firefox's
# registrations, kept because a page saved by the old browser still resolves to them, and
# x-scheme-handler/chrome is Chrome's internal scheme even though Firefox is what registered the
# association here.
#
# This group is still the weakest pin in the file. Browsers write the *user* file every time you
# click "make default", and the header's search order gives that file priority, so
# ~/.config/mimeapps.list is what actually answers day to day. What this block sets is where a
# fresh account, or one whose user file has been cleared, lands. Changing it here does not change
# a machine whose user file already names a browser; that takes
# `xdg-settings set default-web-browser`.
#
# Gated on the graphical role; reads it via config.my.roles (NixOS class, like dolphin.nix).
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
      # "whatever this app supports". The header explains each group. The generated
      # playback block below is the only part not chosen line by line.
      handPinned = pkgs.writeText "mimeapps-hand-pinned" ''
        inode/directory=org.kde.dolphin.desktop

        x-scheme-handler/http=google-chrome.desktop
        x-scheme-handler/https=google-chrome.desktop
        x-scheme-handler/about=google-chrome.desktop
        x-scheme-handler/unknown=google-chrome.desktop
        x-scheme-handler/chrome=google-chrome.desktop
        text/html=google-chrome.desktop
        application/xhtml+xml=google-chrome.desktop
        application/x-extension-htm=google-chrome.desktop
        application/x-extension-html=google-chrome.desktop
        application/x-extension-shtml=google-chrome.desktop
        application/x-extension-xhtml=google-chrome.desktop
        application/x-extension-xht=google-chrome.desktop

        application/pdf=org.gnome.Papers.desktop
        image/vnd.djvu=org.gnome.Papers.desktop
        image/vnd.djvu+multipage=org.gnome.Papers.desktop
        application/epub+zip=calibre-ebook-viewer.desktop
        application/x-mobipocket-ebook=calibre-ebook-viewer.desktop
        application/vnd.oasis.opendocument.text=writer.desktop
        application/vnd.oasis.opendocument.spreadsheet=calc.desktop
        application/vnd.oasis.opendocument.presentation=impress.desktop
        application/vnd.openxmlformats-officedocument.wordprocessingml.document=writer.desktop
        application/vnd.openxmlformats-officedocument.spreadsheetml.sheet=calc.desktop
        application/vnd.openxmlformats-officedocument.presentationml.presentation=impress.desktop
        application/msword=writer.desktop
        application/vnd.ms-excel=calc.desktop
        application/vnd.ms-powerpoint=impress.desktop
        application/rtf=writer.desktop
        text/csv=calc.desktop

        text/plain=dev.zed.Zed.desktop
        text/markdown=dev.zed.Zed.desktop
        text/x-markdown=dev.zed.Zed.desktop
        text/x-log=dev.zed.Zed.desktop
        text/x-patch=dev.zed.Zed.desktop
        application/json=dev.zed.Zed.desktop
        application/toml=dev.zed.Zed.desktop
        application/yaml=dev.zed.Zed.desktop
        application/sql=dev.zed.Zed.desktop
        application/xml=dev.zed.Zed.desktop
        application/x-shellscript=dev.zed.Zed.desktop
        text/javascript=dev.zed.Zed.desktop
        text/css=dev.zed.Zed.desktop
        text/rust=dev.zed.Zed.desktop
        text/x-go=dev.zed.Zed.desktop
        text/x-python=dev.zed.Zed.desktop
        text/x-lua=dev.zed.Zed.desktop
        text/x-java=dev.zed.Zed.desktop
        text/x-csrc=dev.zed.Zed.desktop
        text/x-chdr=dev.zed.Zed.desktop
        text/x-c++src=dev.zed.Zed.desktop
        application/x-ruby=dev.zed.Zed.desktop
        application/x-gdscript=dev.zed.Zed.desktop
        application/x-subrip=dev.zed.Zed.desktop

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
