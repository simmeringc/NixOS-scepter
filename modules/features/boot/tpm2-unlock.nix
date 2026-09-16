# TPM2 unlock of the encrypted root: no passphrase at boot on this machine, the
# passphrase everywhere else.
#
# What it is. systemd-cryptenroll adds a second keyslot to the root container whose key
# is sealed by the TPM chip against measurements of the boot path (PCRs). At boot the
# systemd initrd (on by default in this nixpkgs) asks the chip; if the measured boot
# matches the enrolment, the chip releases the key and the disk opens with no prompt.
# Anything else, the disk in another machine, a different firmware, a different
# Secure Boot state, and the chip refuses, and systemd-cryptsetup falls back to the
# passphrase prompt exactly as before. The passphrase slot stays; this adds, never
# replaces. Staged-rollout step 5 (backlog/2026-08-19_staged-rollout.md).
#
# What is declared here and what is not. The module makes the initrd TRY the TPM
# (crypttab `tpm2-device=auto`) and keeps the initrd's TPM support on. The keyslot itself
# is enrolled ONCE by hand, because it needs the current passphrase and the chip on this
# board: the procedure is Part 6 of subsystems/portability/2026-09-03_root-reinstall.md.
# Until it has run, this option changes nothing visible: the TPM attempt fails silently
# and the prompt appears.
#
# Which PCRs, and why they change later. Enrolled against 0+2+7: firmware code, option
# ROMs, Secure Boot policy. Those survive kernel and bootloader updates, which is what
# makes an unsigned boot chain liveable; binding PCR 4 (the loaded bootloader and kernel)
# would need a re-enrolment at every generation. The cost of that choice, stated: with
# Secure Boot off, another operating system booted on THIS board measures the same
# 0+2+7, so the TPM protects against the disk leaving the machine, not against someone
# at the machine with a USB stick. Lanzaboote (boot/secure-boot.nix) closes that: with
# our keys enrolled and Secure Boot on, PCR 7 holds a policy nobody can reproduce
# without the signing key, and the enrolment is redone against 7 alone then. Every
# enrolment is a keyslot change, so the root header is re-taken after it
# (rotate-keys root S6).
{
  flake.modules.nixos.tpm2-unlock =
    { config, lib, ... }:
    let
      cfg = config.my.boot.tpm2Unlock;
    in
    {
      options.my.boot.tpm2Unlock = {
        enable = lib.mkEnableOption "TPM2 unlock of the encrypted root (systemd initrd tries the chip, passphrase as fallback)";
        device = lib.mkOption {
          type = lib.types.str;
          default = "cryptroot";
          description = "The boot.initrd.luks.devices entry to unlock through the TPM; hardware/nixos-scepter.nix names it.";
        };
      };

      config = lib.mkIf cfg.enable {
        assertions = [
          {
            assertion = config.boot.initrd.systemd.enable;
            message = "my.boot.tpm2Unlock needs the systemd initrd: the scripted initrd has no TPM2 unlock path.";
          }
          {
            assertion = builtins.hasAttr cfg.device config.boot.initrd.luks.devices;
            message = "my.boot.tpm2Unlock.device names '${cfg.device}', which is not a boot.initrd.luks.devices entry.";
          }
        ];

        # Explicit even though it is this nixpkgs's default: this is the option the whole
        # feature stands on, and a default is a thing that moves.
        boot.initrd.systemd.tpm2.enable = true;

        # `tpm2-device=auto`: try any TPM2 the initrd finds, then fall back to the prompt.
        # Nothing here names the keyslot or the PCRs; those live in the header, written by
        # the enrolment.
        boot.initrd.luks.devices.${cfg.device}.crypttabExtraOpts = [ "tpm2-device=auto" ];
      };
    };
}
