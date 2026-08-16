# Mount policy for everything udisks2 mounts for the desktop: removable media, plus the
# internal data disks a file manager offers in its sidebar. Adds noexec to all of them.
#
# udisks already applies nosuid and nodev to these mounts, so the gap this closes is the
# third one. A udisks mount is executable by default, which means a binary sitting on any
# drive attached to this machine can be run straight off it, and nothing about a drive
# being removable makes its contents trustworthy. There is no application sandboxing on
# this host to fall back on (no AppArmor, no SELinux, no Flatpak), so the mount options
# are the whole control. nosuid and nodev are restated explicitly rather than left
# implicit, so this file states the policy instead of half of it.
#
# The cost, stated plainly: nothing on those drives can be executed in place any more.
# Copy it to the SSD first, or mount that one volume deliberately with `sudo mount -o
# exec`. Reading, writing, media and documents are all unaffected; this touches only the
# exec bit. Companion to hidden-disks.nix, which governs which disks udisks may see at
# all; this one governs how it mounts the ones that remain.
#
# The [defaults] section MERGES with udisks' per-filesystem defaults rather than
# replacing them, so vfat/exfat/ntfs3 keep their own uid/gid/iocharset handling. Never
# restate those here: udisks' builtin table is what keeps a user-owned mount usable, and
# a partial copy of it in this file would rot silently into root-owned mounts.
{
  flake.modules.nixos.udisks-mounts =
    { config, lib, ... }:
    let
      cfg = config.my.security.udisksMounts;
    in
    {
      options.my.security.udisksMounts.noexec = lib.mkEnableOption ''
        noexec (plus explicit nosuid/nodev) on every filesystem udisks2 mounts. Verify
        after changing it by remounting a drive and reading `findmnt`: the options must
        still carry uid=1000, because losing that means the merge did not happen and the
        mount has gone root-owned
      '';

      config = lib.mkIf cfg.noexec {
        environment.etc."udisks2/mount_options.conf".text = ''
          [defaults]
          defaults=noexec,nosuid,nodev
        '';
      };
    };
}
