# secrets/

sops-encrypted secrets, decrypted by sops-nix to `/run/secrets` at activation
(`modules/features/security/sops.nix`). The rules are in `.sops.yaml`, which carries only the
age **public** key.

The encrypted `secrets.yaml` is not published. It holds the restic repository password, the
object-storage keys and the data vault's keyfile.

To build this repo yourself, either:

- generate an age key, put its public half in `.sops.yaml`, and create `secrets.yaml` here
  with `sops`, holding the secrets the enabled modules declare; or
- set `my.security.sops.enable = false` in the host file, along with the two features that
  read secrets, `my.services.mediaVault.enable` and `my.storage.diskManager.enable` (restic
  is already off in the host). The configuration then evaluates without a `secrets.yaml`.

Personal values elsewhere (mail accounts, the disk's serial in `hardware/`) are
placeholders, `example.com` addresses and `SERIAL-REDACTED`; replace them with your own.
