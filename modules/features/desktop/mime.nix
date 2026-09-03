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
# that type's text/x-markdown alias, and the text editor's desktop entry claims only
# text/plain (true of GNOME Text Editor now and of Zed before it, 2026-09-02). Without
# an explicit default the ebook viewer is the sole claimant and wins. Both spellings are
# listed because callers query either the canonical type or the alias.
#
# images specifically: every installed claimant for the image types is an editor or a browser
# (Aseprite, Pinta, GIMP, Krita, satty, Chrome, Brave), so with nothing pinned the first entry in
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
# source code specifically: the text editor's desktop entry claims text/plain and nothing
# else, so every other code type had no handler at all and double-clicking a .json or a .py
# did nothing. The
# list is curated, not exhaustive: these are the types worth a double-click. A pin works even
# though the editor's desktop file does not declare the type, because the default is resolved from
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
# web specifically: Brave is the browser as of 2026-08-25, replacing Chrome, which stays
# installed for the --app windows (comms/fastmail.nix, input/web-configurators.nix) and so is
# still a claimant for every type in this block. Two claimants is exactly the case the pin
# exists for: unpinned, these types would fall to whatever sorts first, which is the browser
# nobody chose. Firefox was removed 2026-08-23; see
# subsystems/browsers/2026-08-23_chrome-only.md.
#
# The list runs wider than Brave's own MimeType line: the x-extension-* spellings are Firefox's
# registrations, kept because a page saved by the old browser still resolves to them, and
# x-scheme-handler/chrome is Chromium's internal scheme (Brave answers it too) even though
# Firefox is what registered the association here.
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

        x-scheme-handler/http=brave-browser.desktop
        x-scheme-handler/https=brave-browser.desktop
        x-scheme-handler/about=brave-browser.desktop
        x-scheme-handler/unknown=brave-browser.desktop
        x-scheme-handler/chrome=brave-browser.desktop
        text/html=brave-browser.desktop
        application/xhtml+xml=brave-browser.desktop
        application/x-extension-htm=brave-browser.desktop
        application/x-extension-html=brave-browser.desktop
        application/x-extension-shtml=brave-browser.desktop
        application/x-extension-xhtml=brave-browser.desktop
        application/x-extension-xht=brave-browser.desktop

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

        text/plain=org.gnome.TextEditor.desktop
        text/markdown=org.gnome.TextEditor.desktop
        text/x-markdown=org.gnome.TextEditor.desktop
        text/x-log=org.gnome.TextEditor.desktop
        text/x-patch=org.gnome.TextEditor.desktop
        application/json=org.gnome.TextEditor.desktop
        application/toml=org.gnome.TextEditor.desktop
        application/yaml=org.gnome.TextEditor.desktop
        application/sql=org.gnome.TextEditor.desktop
        application/xml=org.gnome.TextEditor.desktop
        application/x-shellscript=org.gnome.TextEditor.desktop
        text/javascript=org.gnome.TextEditor.desktop
        text/css=org.gnome.TextEditor.desktop
        text/rust=org.gnome.TextEditor.desktop
        text/x-go=org.gnome.TextEditor.desktop
        text/x-python=org.gnome.TextEditor.desktop
        text/x-lua=org.gnome.TextEditor.desktop
        text/x-java=org.gnome.TextEditor.desktop
        text/x-csrc=org.gnome.TextEditor.desktop
        text/x-chdr=org.gnome.TextEditor.desktop
        text/x-c++src=org.gnome.TextEditor.desktop
        application/x-ruby=org.gnome.TextEditor.desktop
        application/x-gdscript=org.gnome.TextEditor.desktop
        application/x-subrip=org.gnome.TextEditor.desktop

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
