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
#   gamescope-run -f -W 3840 -H 2160 -w 2560 -h 1440 --force-grab-cursor --backend sdl -- %command%
#
# gamescope-run, NOT gamescope: see the loader note on the wrapper below. Bare gamescope in
# launch options fails on this machine with an error that looks like a GPU fault.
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
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # Steam exports an LD_LIBRARY_PATH pointing at its bundled Ubuntu runtime, and every
      # binary it launches inherits it. That path poisons the loader for anything built
      # against nixpkgs: even plain coreutils dies with "libattr.so.1: version ATTR_1.3 not
      # found". gamescope is a nixpkgs binary, so launched from Steam it fails to resolve
      # its own libraries and aborts with "Failed to create backend", which reads like a GPU
      # problem and is not one.
      #
      # So gamescope runs with the loader variables cleared, and the game gets them back.
      # Both are needed: Steam's 32-bit overlay lives in LD_PRELOAD, and its own launch
      # wrappers genuinely need LD_LIBRARY_PATH. Restoring via an env argv array rather than
      # a shell string because these paths contain spaces (game directories like
      # "Tyr Playtest"), which word-splitting would tear apart.
      gamescopeRun = pkgs.writeShellApplication {
        name = "gamescope-run";
        runtimeInputs = [ config.programs.gamescope.package ];
        text = ''
          # Split our own argv at the first "--": gamescope's flags, then the game command.
          gs=()
          while (( $# )); do
            if [[ $1 == -- ]]; then shift; break; fi
            gs+=("$1"); shift
          done

          restore=()
          if [[ -n ''${LD_LIBRARY_PATH-} ]]; then restore+=("LD_LIBRARY_PATH=$LD_LIBRARY_PATH"); fi
          if [[ -n ''${LD_PRELOAD-} ]]; then restore+=("LD_PRELOAD=$LD_PRELOAD"); fi

          # `unset` is a shell BUILTIN, and it has to be. Steam's LD_LIBRARY_PATH is broken
          # enough that coreutils cannot load under it, so clearing this with `env -u` fails
          # before env has run: "env: libattr.so.1: version ATTR_1.3 not found". Only a
          # builtin can get us out, because it spawns nothing.
          unset LD_LIBRARY_PATH LD_PRELOAD

          # The inner `env` is safe: by the time it runs the variables are already gone, so
          # it loads normally and re-exports them for the game alone.
          # The device flag goes FIRST so anything the caller passes overrides it.
          exec gamescope ${
            lib.optionalString (
              config.my.gaming.gamescope.preferVkDevice != ""
            ) "--prefer-vk-device ${config.my.gaming.gamescope.preferVkDevice}"
          } ''${gs[@]+"''${gs[@]}"} -- env ''${restore[@]+"''${restore[@]}"} "$@"
        '';
      };
    in
    {
      options.my.gaming.gamescope = {
        enable = lib.mkEnableOption "gamescope, so a game can hold a keyboard grab under niri";

        preferVkDevice = lib.mkOption {
          type = lib.types.str;
          default = "";
          example = "10de:2c02";
          description = ''
            Vulkan device gamescope composites on, as `vendor:device` (from
            /sys/class/drm/card*/device/{vendor,device}). Passed as --prefer-vk-device.

            REQUIRED on a two-GPU machine, and its absence is the single worst failure mode
            of this whole feature. gamescope defaults to the first Vulkan device it
            enumerates, which here is the AMD iGPU, while a game renders on the NVIDIA card.
            The two cannot share buffers, so gamescope composites nothing at all: no window
            appears, the game runs invisibly at full tilt, and gamescope itself burns zero
            CPU. Nothing is logged as an error, which makes it look like the game failed to
            launch rather than a device mismatch.

            Set this to whichever card the GAME renders on, not the one niri renders on.

            Note that the first launch on a cold NVIDIA shader cache takes well over 30
            seconds to produce any output at all. That is normal and is not a hang.
          '';
        };
      };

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

        # The launcher Steam should actually call. Never put bare `gamescope` in a game's
        # launch options on this machine: it will fail for the loader reason above.
        environment.systemPackages = [ gamescopeRun ];
      };
    };
}
