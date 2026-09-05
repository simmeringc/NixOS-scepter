# Cryptomator, its command-line unlocker, and the exFAT tools, for the T7 Shield: the
# portable copy of everything lives in a Cryptomator vault on the drive's exFAT, so that
# it opens on the Mac with the app already in use there, and on Windows or a phone
# (subsystems/storage/2026-09-04_t7-lock.md). Nothing else on this machine uses these.
# exfatprogs is for the one-time fresh format of the drive before the vault is made, and
# for fsck afterwards.
#
# Opening the drive here is by hand, as the user, no root: the Cryptomator app (unlock,
# reveal), or `cryptomator-cli unlock` for a scripted mount. The vault folder is `encrypted/` at
# the drive's root.
{
  flake.modules.nixos.cryptomator =
    { config, lib, pkgs, ... }:
    let
      cfg = config.my.storage.cryptomator;
    in
    {
      options.my.storage.cryptomator.enable =
        lib.mkEnableOption "Cryptomator, cryptomator-cli and exfatprogs, for opening and making the locked T7";

      config = lib.mkIf cfg.enable {
        environment.systemPackages = [
          pkgs.cryptomator
          pkgs.cryptomator-cli
          pkgs.exfatprogs
        ];
      };
    };
}
