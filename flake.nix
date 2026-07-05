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

    # OpenWhispr: open-source Wispr Flow alternative for local voice dictation. Ships its own
    # NixOS module (nixosModules.default) and a prebuilt-AppImage package; consumed by
    # modules/features/ai/openwhispr.nix. Follows our nixpkgs so it cannot drift onto a
    # second copy of it.
    openwhispr = {
      url = "github:OpenWhispr/openwhispr";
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
