# Disks that must never reach the desktop: hidden from udisks2 by serial number.
#
# A dual-boot Windows partition is the case this exists for. ntfs3 does not read NTFS
# security descriptors, so a mounted Windows volume reports every file as owned by the
# local user with permissive bits: the registry hives, the pagefile, and every profile
# under Users/ become readable and writable by anything running as that user. Nothing
# on this host sandboxes that (no AppArmor, no SELinux, no Flatpak), so the only real
# control is not exposing the volume in the first place.
#
# The block belongs at udisks2 because that is the door these volumes come through:
# they are not in fstab, they appear because file managers offer them via
# udisks/gvfs/KIO (Dolphin included) and one click mounts them over polkit.
# UDISKS_IGNORE=1 makes udisks2 stop exposing the device entirely, so it is
# absent from file managers AND from udisksctl.
#
# Matched on ID_SERIAL_SHORT, and matched per DISK rather than per filesystem, for two
# reasons: kernel names (nvme1n1) are enumeration order and can move between boots, and
# a partition inherits its parent disk's ID_* properties, so one line covers the ESP,
# the recovery partition and the data partition together. Never widen this to match a
# filesystem type instead; other NTFS volumes on this host are wanted.
#
# Ordering is load-bearing: extraRules lands in 99-local.rules, which runs after
# 60-persistent-storage.rules, which is what sets ID_SERIAL_SHORT. A lower-numbered
# file would match nothing and fail silently.
#
# What this deliberately does NOT do. Root still mounts a hidden disk on purpose with
# `sudo mount`, which is the intended escape hatch, not a hole (this user is in wheel
# with passwordless sudo, so treat it as protection against accident and against
# unprivileged processes, not against a determined admin). Booting is untouched: the
# firmware and systemd-boot never consult udev, so a dual-boot entry keeps working.
{
  flake.modules.nixos.hidden-disks =
    { config, lib, ... }:
    let
      cfg = config.my.security.hiddenDisks;
    in
    {
      options.my.security.hiddenDisks = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "TPBF2503310120100275" ];
        description = ''
          Disk serial numbers (udev `ID_SERIAL_SHORT`) to hide from udisks2. Every
          partition on a listed disk disappears from file managers and from
          `udisksctl`, so no process running as the user can mount it. Read a serial
          with `udevadm info --query=property --name=/dev/<disk> | grep ID_SERIAL_SHORT`.
        '';
      };

      config = lib.mkIf (cfg != [ ]) {
        services.udev.extraRules = lib.concatMapStrings (serial: ''
          SUBSYSTEM=="block", ENV{ID_SERIAL_SHORT}=="${serial}", ENV{UDISKS_IGNORE}="1"
        '') cfg;
      };
    };
}
