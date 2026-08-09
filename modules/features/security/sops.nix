# Secrets backbone: sops-nix decrypting secrets/secrets.yaml (committed ciphertext)
# into /run/secrets at activation. Consumers (restic.nix, rclone-media.nix) declare
# their own sops.secrets.* entries; this file only wires the machinery. Landed ahead
# of README.md §7's disko step, deliberately: backups need credentials, and backups
# must predate the disk-wipe reinstall. See docs/backups/backup-encryption-plan_08-08-26.md.
{
  flake.modules.nixos.sops =
    { config, lib, ... }:
    let
      cfg = config.my.security.sops;
    in
    {
      options.my.security.sops.enable =
        lib.mkEnableOption "sops-nix secrets (age-encrypted secrets/secrets.yaml decrypted to /run/secrets)";

      config = lib.mkIf cfg.enable {
        sops = {
          # The repo's one secrets file. Referencing it as a Nix path copies it into the
          # world-readable store, which is safe precisely because it is ciphertext; only
          # the age key below can open it.
          defaultSopsFile = ../../../secrets/secrets.yaml;

          # Standalone age key, generated once (2026-08-08) and backed up in Bitwarden.
          # NOT derived from the SSH host key: the Phase 3 reinstall replaces host keys,
          # and the key that guards the backups must survive that wipe. Unencrypted on
          # disk on purpose (the machine must decrypt unattended at boot); its at-rest
          # protection is the Phase 3 LUKS layer. Revisit the path when impermanence
          # lands (it must live on the persisted volume).
          age.keyFile = "/home/simmeringc/.config/sops/age/keys.txt";

          # Never mint a key silently: a fresh machine must restore the Bitwarden key,
          # not generate a new one that can't read the committed secrets.
          age.generateKey = false;
        };
      };
    };
}
