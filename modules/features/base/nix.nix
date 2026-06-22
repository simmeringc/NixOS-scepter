# Nix daemon + nixpkgs baseline. Always on.
# (No-arg module: written as a bare attrset because it reads no config/lib/pkgs.)
{
  flake.modules.nixos.base = {
    nix.settings.experimental-features = [
      "nix-command"
      "flakes"
    ];
    nixpkgs.config.allowUnfree = true;

    # Light, generation-preserving garbage collection. Runs weekly and frees only store
    # paths that no generation references (build leftovers, fetched sources, dead
    # dev-shell/`./result` roots). Crucially `options` is left empty: we do NOT pass
    # --delete-old / --delete-older-than, so no bootable generation is ever removed and the
    # full rollback history stays intact. To prune generations is a deliberate manual act
    # (`sudo nix-collect-garbage -d` or `--delete-older-than 30d`), never automatic.
    nix.gc = {
      automatic = true;
      dates = "weekly";
      options = ""; # explicit: keep every generation, collect dead paths only
    };

    # Deduplicate identical files in the store via hardlinks as paths are added. Reclaims
    # space without deleting anything. Affects new store paths; run `nix-store --optimise`
    # once to dedupe what is already there.
    nix.settings.auto-optimise-store = true;
  };
}
