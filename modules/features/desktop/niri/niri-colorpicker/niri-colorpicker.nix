# Color picker for the niri session (the ColorSlurp equivalent): Eyedropper, patched.
# niri's portal PickColor works but is a bare crosshair with no hotkey trigger, so the
# patch builds the picker into the app: a frozen-frame zoom-loupe picker on a
# layer-shell overlay, capturing one output via wlr-screencopy (the hyprpicker path:
# no PNG round trip, and the invisible outputs — niri-desktops parking, Sunshine
# stream — stay out of the frame, by exact names the sunshine plug-day runbook
# renames); left
# click picks, scroll zooms, Escape cancels, portal fallback off-niri. Plus a --pick
# flag for the Caps+E bind in config.kdl. A hotkey pick ends on the clipboard with a
# notification and never presents the window; the color still lands in the app's history.
# Single-output mapping assumption; rebase the patch on version bumps.
{
  flake.modules.homeManager.niri =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      # Gate + default: the standalone stub osConfig defines only my.roles.
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      # gtk4-layer-shell is linked via direct FFI in the patch (overlay-layer picker
      # surface). The patch adds wayland screencopy crates to Cargo.{toml,lock}, so the
      # cargo dependencies are re-vendored from the patched source; update the hash
      # whenever the patch changes the lockfile.
      eyedropper = pkgs.eyedropper.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ./eyedropper-builtin-loupe-picker.patch ];
        buildInputs = (old.buildInputs or [ ]) ++ [ pkgs.gtk4-layer-shell ];
        cargoDeps = pkgs.rustPlatform.fetchCargoVendor {
          src = pkgs.applyPatches {
            inherit (old) src;
            patches = [ ./eyedropper-builtin-loupe-picker.patch ];
          };
          name = "eyedropper-patched-cargo-vendor";
          hash = "sha256-2ET2AyHr0Gg5ZIfI9R3ZiR0Ow+/h9OQYkweri4va0Ao=";
        };
      });
    in
    {
      config = lib.mkIf onNiri {
        home.packages = [ eyedropper ];

        # Single-instance app: --pick forwards over D-Bus to a running instance, so a
        # pre-update instance keeps serving old code forever. On switch, kill any
        # eyedropper not running this generation's binary; it relaunches on next use.
        home.activation.restartStaleEyedropper = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          for pid in $(ls /proc | grep -E '^[0-9]+$'); do
            exe=$(readlink /proc/"$pid"/exe 2>/dev/null) || continue
            case "$exe" in
              *-eyedropper-*/bin/*)
                case "$exe" in
                  ${eyedropper}/*) ;;
                  *) kill "$pid" 2>/dev/null || true ;;
                esac
                ;;
            esac
          done
        '';
      };
    };
}
