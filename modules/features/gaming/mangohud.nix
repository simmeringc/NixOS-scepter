# MangoHud: the in-game FPS / frametime overlay. It is a Vulkan and OpenGL layer loaded
# into the game process itself, not a compositor overlay, so it is per-process by design
# and can never become a desktop-wide HUD (window-capture/2026-08-18_capture-stack.md,
# which specified this wiring before there was anything to wire).
#
# Off until a game asks for it. The layer ships disabled and activates only when the
# process has MANGOHUD=1 in its environment, which is why this is per-game rather than
# Steam-wide: the Steam client is itself a GL application, so a blanket enable paints the
# HUD across the store and the library. Per game, in Steam:
#
#     Properties > General > Launch Options:   MANGOHUD=1 %command%
#
# Both architectures, deliberately. pkgs.mangohud is 64-bit only and carries no
# mangohud32 passthru, so a 32-bit title finds no layer at all and simply shows nothing —
# a silent failure, not an error. Modern titles are 64-bit; pkgsi686Linux.mangohud is
# cheap insurance against spending an evening on an old one.
#
# programs.steam.extraPackages, not environment.systemPackages: Steam runs in an FHS env
# and games run inside pressure-vessel below that. extraPackages is what puts the Vulkan
# layer somewhere a game process can actually find it.
#
# Anti-cheat: safe with EasyAntiCheat titles. The Steam Deck's own performance overlay is
# MangoHud, and it runs over EAC games daily, so this is the most-tested overlay path on
# Linux rather than an exotic one.
{
  flake.modules.nixos.mangohud =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf config.my.gaming.steam.enable {
        programs.steam.extraPackages = [
          pkgs.mangohud
          pkgs.pkgsi686Linux.mangohud
        ];
      };
    };

  # The overlay's settings. Twenty lines of key=value, so they live here rather than
  # behind GOverlay (the config GUI, rejected for exactly that reason). Every line is an
  # independent switch: delete one and that readout disappears, nothing else moves.
  flake.modules.homeManager.mangohud =
    {
      osConfig,
      lib,
      ...
    }:
    {
      config = lib.mkIf (osConfig.my.gaming.steam.enable or false) {
        xdg.configFile."MangoHud/MangoHud.conf".text = ''
          # Read by the layer when the game starts, so a change needs only a game restart —
          # but this file is a store symlink, so the EDIT belongs in the repo, not here.

          ## Placement and legibility
          position=top-left
          font_size=32
          background_alpha=0.4
          round_corners=8

          ## Frame rate: the number, and the graph that shows whether it is smooth
          fps
          frametime
          frame_timing=1

          ## GPU
          gpu_stats
          gpu_load_change
          gpu_temp
          gpu_core_clock
          gpu_power
          vram

          ## CPU
          cpu_stats
          cpu_load_change
          cpu_temp
          ram

          ## Keys, in game. Right Shift drives what is on screen, Left Shift drives
          ## recording — MangoHud's own split, kept rather than reinvented. Written out
          ## even where a line matches the built-in default, so the whole set is visible
          ## in one place and any single one can be moved without learning the rest.
          ##
          ## Safe as bound: niri binds nothing on F9-F12, and Steam's screenshot key is a
          ## bare F12, so every combination below reaches the game untouched.
          toggle_hud=Shift_R+F12
          toggle_hud_position=Shift_R+F11
          toggle_preset=Shift_R+F10
          reload_cfg=Shift_L+F4
          toggle_logging=Shift_L+F2

          ## Cycles the frame cap. Inert until fps_limit is given values to cycle
          ## through (e.g. fps_limit=0,60,30 — 0 means uncapped); bound now so the key
          ## is reserved and the dial is one line away.
          toggle_fps_limit=Shift_L+F1
        '';
      };
    };
}
