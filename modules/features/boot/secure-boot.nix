# Secure Boot with our own keys: the firmware boots only what this repo built.
#
# lanzaboote signs every generation's kernel and initrd into one unified EFI image with
# keys this machine made (sbctl, in /var/lib/sbctl), installs it in place of systemd-boot,
# and the firmware, once those keys are enrolled and Secure Boot is on, refuses anything
# else: a tampered kernel, a stick with a different loader, an initrd that was not ours.
# Staged-rollout step 5, second half, after TPM2 unlock (boot/tpm2-unlock.nix); the
# procedure, with its firmware steps and the Windows BitLocker caveat, is Part 7 of
# subsystems/portability/2026-09-03_root-reinstall.md.
#
# OFF until the keys exist. Enabling this before `sbctl create-keys` has run fails the
# switch (no key to sign with), and enabling Secure Boot in the firmware before the keys
# are enrolled blocks the boot. So: sbctl is installed regardless of the option, the
# keys are made by hand, then the option goes on, then the firmware. Each is one reboot.
#
# What it keeps from base/boot.nix: lanzaboote reads consoleMode, editor and
# configurationLimit from the systemd-boot options, so the menu keeps its mode and its
# forty generations. What changes for the TPM: enrolling our keys changes PCR 7 (the
# Secure Boot policy), so the TPM keyslot is re-enrolled afterwards against PCR 7, which
# is now a policy nobody can reproduce without our signing key. Measured boot proper
# (lanzaboote's pcrlock mode, PCRs 0+4+7 with a predicted policy per generation) is the
# later refinement, deliberately not here: it caps generations at eight and systemd
# still calls it experimental.
{
  flake.modules.nixos.secure-boot =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.boot.secureBoot;
    in
    {
      options.my.boot.secureBoot.enable =
        lib.mkEnableOption "Secure Boot via lanzaboote with this machine's sbctl keys (keys must exist first; runbook Part 7)";

      config = lib.mkMerge [
        {
          # Present before the option is on: `sbctl create-keys` and, later, `sbctl verify`
          # and `sbctl status` are the operator's tools for every step of Part 7.
          environment.systemPackages = [ pkgs.sbctl ];
        }
        (lib.mkIf cfg.enable {
          # lanzaboote replaces the systemd-boot installer; both at once is an error.
          boot.loader.systemd-boot.enable = lib.mkForce false;
          boot.lanzaboote = {
            enable = true;
            pkiBundle = "/var/lib/sbctl";
          };
        })
      ];
    };
}
