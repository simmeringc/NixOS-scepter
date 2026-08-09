# Color picker for the niri session (the ColorSlurp equivalent): Eyedropper, patched.
# niri's portal PickColor works but is a bare crosshair with no hotkey trigger, so the
# patch builds the picker into the app: a frozen-frame zoom-loupe picker on a
# layer-shell overlay (one frame via org.gnome.Shell.Screenshot, dialog-free; left
# click picks, Escape cancels; portal fallback off-niri) plus a --pick flag for the
# Caps+6 bind in config.kdl. A hotkey pick ends on the clipboard with a notification
# and never presents the window; the color still lands in the app's history.
# Single-output mapping assumption (README.md §2); rebase the patch on version bumps.
{
  flake.modules.homeManager.niri =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      # Gate + default per README.md §5.4.
      onNiri = (osConfig.my.desktop.environment or "gnome") == "niri";

      # Patch touches only src/*.rs, so the vendored cargo deps hash is unaffected.
      # gtk4-layer-shell is linked via direct FFI in the patch (overlay-layer picker
      # surface), deliberately not via the binding crate, which would change Cargo.lock.
      eyedropper = pkgs.eyedropper.overrideAttrs (old: {
        patches = (old.patches or [ ]) ++ [ ./eyedropper-builtin-loupe-picker.patch ];
        buildInputs = (old.buildInputs or [ ]) ++ [ pkgs.gtk4-layer-shell ];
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
