# Secrets backbone: sops-nix decrypting secrets/secrets.yaml (committed ciphertext)
# into /run/secrets at activation. Consumers (restic.nix) declare their own
# sops.secrets.* entries; this file only wires the machinery. Landed ahead
# of the disko step in backlog/2026-08-19_staged-rollout.md, deliberately: backups need credentials, and backups
# must predate the disk-wipe reinstall. See subsystems/storage/2026-08-08_backup-encryption-plan.md.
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

          # Standalone age key, generated once and backed up in Bitwarden.
          # NOT derived from the SSH host key: the Phase 3 reinstall replaces host keys,
          # and the key that guards the backups must survive that wipe. Unencrypted on
          # disk on purpose (the machine must decrypt unattended at boot); its at-rest
          # protection is the LUKS2 root (landed 2026-09-03). Impermanence was declined
          # (backlog/2026-09-04_impermanence.md), so the path stays in home.
          age.keyFile = "${config.my.user.home}/.config/sops/age/keys.txt";

          # Never mint a key silently: a fresh machine must restore the Bitwarden key,
          # not generate a new one that can't read the committed secrets.
          age.generateKey = false;
        };

        # The key lives under /home, and the activation script that installs the secrets
        # runs inside the initrd, before stage 2 mounts anything not marked for boot. On
        # the reinstalled system that meant "cannot read keyfile" at every boot, no
        # /run/secrets at all, and secrets that appeared only after the next switch
        # (found 2026-09-04: the vault's keyfile was missing and it fell back to the
        # passphrase). /home is a subvolume of the same encrypted root, so mounting it in
        # the initrd costs nothing; it is what sops-nix asks for when the key is in home.
        fileSystems."/home".neededForBoot = true;

        # The key is restored by hand from the T7 (exFAT, no modes), so it arrives 644 and
        # the security-surface check reports it exposed. Pin it to 0600 at every boot;
        # `z` only adjusts an existing file and never creates one.
        systemd.tmpfiles.rules = [
          "z ${config.my.user.home}/.config/sops/age/keys.txt 0600 ${config.my.user.name} users -"
        ];
      };
    };
}
