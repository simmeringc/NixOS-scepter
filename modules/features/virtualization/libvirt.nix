# Full-machine virtualization (QEMU/KVM via libvirt). Enable per host with
# my.virtualization.libvirt.enable. This is the "real VM" tier: each guest runs its own
# kernel with hardware-level (KVM) isolation, so it can run any OS (other Linux, Windows,
# BSD) and is the right tool when isolation must be bulletproof. Heavier than containers;
# pair with the podman feature (virtualization/podman.nix) for the lightweight tier.
#
# One-time post-rebuild step: the libvirt "default" NAT network is defined but not
# started, so fresh guests have no network until you start it once (persists after):
#   sudo virsh net-autostart default && sudo virsh net-start default
{
  flake.modules.nixos.libvirt =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.virtualization.libvirt;
    in
    {
      options.my.virtualization.libvirt.enable =
        lib.mkEnableOption "libvirt/QEMU/KVM full virtualization (UEFI + TPM, virt-manager)";

      config = lib.mkIf cfg.enable {
        virtualisation.libvirtd = {
          enable = true;
          # Emulated TPM 2.0. Windows 11 refuses to install without a TPM; harmless for
          # guests that do not use it. (UEFI/OVMF firmware no longer needs configuring
          # here: current nixpkgs ships all OVMF images with QEMU by default, and the old
          # qemu.ovmf submodule was removed.)
          qemu.swtpm.enable = true;
        };

        # GUI to create and drive guests (click through an ISO install, manage snapshots).
        # Also flips on dconf, which virt-manager needs to store its settings. virsh (the
        # scriptable CLI) ships with libvirt itself.
        programs.virt-manager.enable = true;

        # Manage guests without sudo: members of the libvirtd group talk to the system
        # daemon. Merges with the base extraGroups list (base/users.nix).
        users.users.${config.my.user.name}.extraGroups = [ "libvirtd" ];

        # virtio-win driver ISO available on the host. Mount it as a second CD-ROM when
        # installing Windows so it can load paravirtualized disk/network drivers.
        environment.systemPackages = [ pkgs.virtio-win ];
      };
    };
}
