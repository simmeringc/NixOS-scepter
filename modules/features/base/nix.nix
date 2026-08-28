# Nix daemon + nixpkgs baseline. Always on.
# (No-arg module: written as a bare attrset because it reads no config/lib/pkgs.)
{
  flake.modules.nixos.base = {
    nix.settings.experimental-features = [
      "nix-command"
      "flakes"
    ];
    nixpkgs.config.allowUnfree = true;

    # Background-priority builds. This is a daily-driver desktop: nix work at normal
    # priority measurably stalls the compositor's input loop (niri logged "event
    # processing lagging behind by 25-44ms" during an Security Manager pull, 2026-08-09). Idle
    # scheduling propagates to build processes and costs nothing when the machine is
    # otherwise quiet — an intentional rebuild still gets every idle core; it only
    # yields while the foreground is actually busy.
    nix.daemonCPUSchedPolicy = "idle";
    nix.daemonIOSchedClass = "idle";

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

    # Bound how much of the machine one build can claim. The daemon defaults to
    # max-jobs = auto (16 here) with cores = 0, which is sixteen packages each free to spawn
    # a compiler per core, and `--max-jobs` passed from the CLI is discarded because this
    # user is not in trusted-users. That default is what earlyoom kept killing during the
    # patched-kio rebuild - base/earlyoom.nix lists nix in --prefer on purpose, so the kill
    # is the brake working, not a misconfiguration, and the fix belongs here rather than
    # there. 4 x 4 holds the total at one compiler per real core and caps peak memory at
    # four simultaneous C++ links instead of sixteen. Nothing changes for a cached rebuild;
    # this only binds when something is genuinely built from source.
    nix.settings.max-jobs = 4;
    nix.settings.cores = 4;

    # Deduplicate identical files in the store via hardlinks as paths are added. Reclaims
    # space without deleting anything. Affects new store paths; run `nix-store --optimise`
    # once to dedupe what is already there.
    nix.settings.auto-optimise-store = true;
  };
}
