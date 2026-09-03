# Key rotation: `rotate-keys` rolls every credential this machine holds in one run
# (age key, restic password, B2 bucket and master keys, vault passphrase and keyfile,
# header backup), records each value into a file only the operator reads, prints no
# secret, and commits the re-encrypted secrets. The procedure and its history:
# subsystems/security/key-rotation/. Cross-layer in the sense that it reads the vault
# and restic options for the values it needs, so a renamed bucket or a moved vault
# needs no edit here.
{
  flake.modules.nixos.key-rotation =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.security.keyRotation;
      vault = config.my.services.mediaVault;
      restic = config.my.services.restic;
      rotateKeys = pkgs.writeShellApplication {
        name = "rotate-keys";
        runtimeInputs = [
          pkgs.age
          pkgs.sops
          pkgs.restic
          pkgs.backblaze-b2
          pkgs.openssl
          pkgs.jq
          pkgs.python3
          pkgs.git
          pkgs.cryptsetup
          pkgs.util-linux
          pkgs.coreutils
          pkgs.gnused
          pkgs.gnugrep
          pkgs.gawk
        ];
        text = ''
          export VAULT_UUID=${vault.luksUuid}
          export VAULT_MAPPER=${vault.mapperName}
          export VAULT_MOUNT=${vault.mountPoint}
          export B2_ENDPOINT=${restic.s3Endpoint}
          export B2_REPOS="ssd1:${restic.ssd1Bucket} hdd1:${restic.hdd1Bucket}"
          export NIXOS_HOST=${config.networking.hostName}
        ''
        + builtins.readFile ./rotate-keys.sh;
      };
    in
    {
      options.my.security.keyRotation.enable = lib.mkEnableOption "the rotate-keys command";
      config = lib.mkIf cfg.enable {
        environment.systemPackages = [ rotateKeys ];
      };
    };
}
