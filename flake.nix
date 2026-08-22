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
    plasma-manager = {
      url = "github:nix-community/plasma-manager";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };

    # herdr, the agent-aware terminal multiplexer (dev/shell/herdr.nix). Not in nixpkgs,
    # so the package comes from upstream's own flake. Pinned to a release tag, not a
    # branch: the project moves fast and every bump rebuilds a Rust + Zig toolchain from
    # source, so moving it is a deliberate act (bump the tag) rather than something a
    # weekly `airlock pull` does. It is not in the Airlock trusted list either, so when it
    # does move it serves the 30-day unknown-input quarantine.
    herdr = {
      url = "github:herdrdev/herdr/v0.8.2";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Encrypted secrets inside this (public) repo: sops + age. The backbone for the
    # backup layer's credentials (see modules/features/security/sops.nix and
    # subsystems/storage/2026-08-08_backup-encryption-plan.md). Landed ahead of disko, deliberately:
    # backups must exist before the disk-wipe reinstall (backlog/2026-08-19_staged-rollout.md).
    sops-nix = {
      url = "github:Mic92/sops-nix";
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
