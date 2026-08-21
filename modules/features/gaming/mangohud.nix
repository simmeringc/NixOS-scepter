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

          ## Keys, in game. Hyper drives what is on screen; Left Shift drives recording,
          ## left at MangoHud's defaults. Written out even where a line matches the
          ## built-in default, so the whole set is visible in one place and any single
          ## one can move without first discovering what the others are.
          ##
          ## HYPER IS SPELLED OUT BECAUSE IT IS FOUR KEYS. Caps is a modmap to LeftCtrl +
          ## LeftAlt + LeftShift + LeftMeta (input/mac-keys.nix), and MangoHud resolves
          ## keysym names through XStringToKeysym — there is no "Hyper" keysym to name,
          ## so the four are listed and all four must be down. Change the modmap and
          ## these three lines have to follow it.
          ##
          ## Two things fall out of that, both cheap to know and expensive to discover.
          ## MangoHud asks "are all of these down", never "are ONLY these down", so
          ## Hyper+F2 also fires toggle_logging — Shift_L is inside Hyper. And the game
          ## itself sees Ctrl and Shift go down for the length of the chord, which in a
          ## shooter is crouch and sprint: expect a twitch on every toggle. The stock
          ## Shift_R+F12 had neither problem and is one line away if the twitch annoys.
          toggle_hud=Control_L+Alt_L+Shift_L+Super_L+F12
          toggle_hud_position=Control_L+Alt_L+Shift_L+Super_L+F11
          toggle_preset=Control_L+Alt_L+Shift_L+Super_L+F10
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
