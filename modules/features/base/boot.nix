# Bootloader baseline: systemd-boot on UEFI.
# (LUKS / TPM / lanzaboote are staged later. See nixos_readme.md §7.)
{
  flake.modules.nixos.base = {
    boot.loader.systemd-boot.enable = true;
    boot.loader.efi.canTouchEfiVariables = true;
  };
}
