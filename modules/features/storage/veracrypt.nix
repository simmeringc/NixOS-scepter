# VeraCrypt and the exFAT tools, for the T7 Shield: the portable copy of everything is
# locked as a VeraCrypt volume with exFAT inside, so that it opens on macOS and Windows as
# well as here (subsystems/storage/2026-09-04_t7-lock.md). Nothing else on this machine
# uses either package. VeraCrypt is unfree in nixpkgs, permitted by allowUnfree in
# base/nix.nix. exfatprogs is what `veracrypt --create --filesystem=exFAT` shells out to.
#
# Opening the drive is by hand and needs root (VeraCrypt is not a udisks citizen):
#   sudo veracrypt --text --mount /dev/disk/by-partlabel/t7 /mnt/t7 --fs-options=uid=1000,gid=100
#   sudo veracrypt --text --dismount /mnt/t7
{
  flake.modules.nixos.veracrypt =
    { config, lib, pkgs, ... }:
    let
      cfg = config.my.storage.veracrypt;
    in
    {
      options.my.storage.veracrypt.enable =
        lib.mkEnableOption "VeraCrypt and exfatprogs, for opening and making the locked T7";

      config = lib.mkIf cfg.enable {
        environment.systemPackages = [
          pkgs.veracrypt
          pkgs.exfatprogs
        ];
      };
    };
}
