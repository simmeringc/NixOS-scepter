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
      ...
    }:
    {
      config = lib.mkIf config.my.roles.graphical {
        environment.etc."xdg/mimeapps.list".text = ''
          [Default Applications]
          inode/directory=thunar.desktop
          text/markdown=dev.zed.Zed.desktop
          text/x-markdown=dev.zed.Zed.desktop
        '';
      };
    };
}
