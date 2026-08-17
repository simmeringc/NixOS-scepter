# Bootloader baseline: systemd-boot on UEFI.
# (LUKS / TPM / lanzaboote are staged later. See README.md §7.)
{
  flake.modules.nixos.base = {
    boot.loader.systemd-boot.enable = true;
    boot.loader.efi.canTouchEfiVariables = true;

    # The firmware hands systemd-boot a 3840x2160 text console and draws it
    # with a fixed 8x16 bitmap font, so the generation menu is microscopic on
    # the LG. "0" asks for the standard 80x25 mode; the firmware drops the GOP
    # to a low resolution and the panel scales it back up, which is what makes
    # the glyphs large. If this machine's firmware ignores mode 0, try "auto"
    # or "2" instead ("max" goes the wrong way).
    boot.loader.systemd-boot.consoleMode = "0";

    # Every system generation is a menu entry, and there are 300+ of them.
    # Keep the last 10 bootable from the menu; the rest stay in
    # /nix/var/nix/profiles and in git, which is where rollback actually
    # lives. Raising this later re-adds entries on the next rebuild.
    boot.loader.systemd-boot.configurationLimit = 10;
  };
}
