{
  description = "Dendritic NixOS configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    flake-parts.url = "github:hercules-ci/flake-parts";

    import-tree.url = "github:vic/import-tree";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Declarative KDE Plasma config (programs.plasma.*), used by the plasma desktop's
    # session module (modules/features/desktop/kde/plasma-config.nix). Follows our nixpkgs
    # and home-manager so it cannot drift onto a second copy of either.

    # Encrypted secrets inside this (public) repo: sops + age. The backbone for the
    # backup layer's credentials (see modules/features/security/sops.nix and
    # subsystems/storage/2026-08-08_backup-encryption-plan.md). Landed ahead of disko, deliberately:
    # backups must exist before the disk-wipe reinstall (backlog/2026-08-19_staged-rollout.md).
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Application confinement engine: bubblewrap + xdg-dbus-proxy wrappers for GUI apps
    # (the "application door", security/confinement/). Chosen over building our own for
    # its solved D-Bus filtering and portal identity shim; small enough to vendor if
    # upstream stops. Trial criteria and the eject rule:
    # subsystems/security/containment/2026-08-28_sandboxing-posture-map.html.
    nixpak = {
      url = "github:nixpak/nixpak";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Declarative disk layout: partitions, LUKS and filesystems described in
    # hardware/<host>.nix and applied by one script from the installer. Added 2026-09-03
    # for the root reinstall (subsystems/portability/2026-09-03_root-reinstall.md); it
    # also generates the fileSystems and boot.initrd.luks entries, so the hand-kept
    # hardware scan is gone.
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  # Thin entrypoint: hand the whole modules/ tree to import-tree.
  # Every .nix file under modules/ is a flake-parts module, auto-imported.
  # See README.md for the paradigm.
  outputs =
    inputs@{ flake-parts, import-tree, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } (import-tree ./modules);
}
