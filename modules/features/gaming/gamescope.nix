# gamescope: the micro-compositor a game runs inside, so the game can hold a keyboard grab.
#
# This is not a performance or upscaling feature. It is the ONLY mechanism by which a Steam
# game on this machine can stop niri from eating its keys, and that fact is worth stating
# because the obvious alternatives all dead-end:
#
#   - niri's shortcut inhibitor (zwp_keyboard_shortcuts_inhibit_v1) is CLIENT-INITIATED. The
#     window has to ask. No window rule can force it on, and `toggle-keyboard-shortcuts-inhibit`
#     only flips an inhibitor that already exists.
#   - xwayland-satellite (desktop/niri/niri-xwayland.nix), which is what actually runs Proton
#     games here, implements no part of that protocol. So an X11 game can never ask.
#
# gamescope is a native Wayland client and asks on the game's behalf. That is why it is here.
# See docs/gaming-keybind-isolation_08-13-26.md for the full mechanism and the evidence.
#
# Per-game launch options are Steam-side state (README.md 6.3), so they cannot be declared
# here. Set them in Steam under Properties > Launch Options, replacing the executable with
# %command%:
#
#   gamescope -f -W 3840 -H 2160 -w 2560 -h 1440 --force-grab-cursor --backend sdl -- %command%
#
# -W/-H is the output size (DP-3), -w/-h the game's render size, so the game renders at 1440p
# and gamescope scales it. --backend sdl is NOT optional: gamescope's default Wayland backend
# does not lock the cursor properly when nested, and its own Super+* hotkeys fail to bind
# there at all. We do not rely on those hotkeys in any case; the escape hatch is the
# Hyper+Escape niri bind (desktop/niri/config.kdl), which is un-inhibitable by construction
# and therefore strictly more reliable than a hotkey inside the grabbing client.
#
# nixos-class because programs.gamescope needs the system layer: it setcaps the binary for
# capSysNice. Host-opt-in like gaming/steam.nix, since not every graphical host is a gaming
# machine.
{
  flake.modules.nixos.gamescope =
    { config, lib, ... }:
    {
      options.my.gaming.gamescope.enable =
        lib.mkEnableOption "gamescope, so a game can hold a keyboard grab under niri";

      config = lib.mkIf config.my.gaming.gamescope.enable {
        programs.gamescope = {
          enable = true;

          # LANDMINE, leave this off. It setcaps the binary so gamescope can renice its own
          # threads, but Steam launches the game through pressure-vessel, which cannot pass
          # the capability down. gamescope aborts with "failed to inherit capabilities:
          # Operation not permitted" and the game exits instantly, with nothing in the
          # journal: the only trace is Steam's own console-linux.txt. Upstream defaults it
          # off for this reason. The scheduling gain is not worth a launcher that silently
          # does nothing.
          capSysNice = false;
        };
      };
    };
}
