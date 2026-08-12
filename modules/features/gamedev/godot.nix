# Godot 4: game engine + editor (MIT, 2D and 3D). The engine of choice here:
# top-down 2D is its sweet spot, and the whole project format is plain text
# (GDScript, .tscn scenes), which suits the agent workflow: headless runs,
# diffable scenes, git-native.
#
# Landmine: this rides nixos-unstable, so `nix flake update` can bump the engine
# mid-project, and Godot minor releases can shift scene formats and behavior.
# Accepted deliberately (generations + git give rollback); a long-running game
# project should additionally pin its own Godot in a per-project dev shell and win
# over this via PATH when inside the project. That pin only becomes real once
# `direnv allow` has rooted it, which is the whole point of README.md §6.5.
# Worked example: ~/game_dev/dragon_star, pinned to Godot 4.7.1.
{
  flake.modules.homeManager.gamedev =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf (osConfig.my.gamedev.enable or false) {
        home.packages = [ pkgs.godot ];
      };
    };
}
