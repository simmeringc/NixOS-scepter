# The bar's lane pills take the clock's font (patches noctalia-shell).
#
# The stock Workspace widget hardcodes ui.fontFixed (monospace) for its pill labels,
# so the digit row spoke a different face from every other name in the bar - the
# clock and calendar above all. One family for every workspace and lane name, by
# request (2026-08-23): the niri-desktops plugin's overview lane labels and its
# workspace pill were moved to fontDefault in the same change (that plugin is a live
# symlink, no rebuild), and this patch brings the stock pill along. Weight stays the
# widget's own configurable fontWeight ("regular" in live settings since the same
# day; the bold was widget config, not the font).
#
# Same packaging as noctalia-toast-align/: overlay appends to noctalia-shell's patch
# list. On a noctalia bump, rebase alongside the others.
{
  flake.modules.nixos.desktop =
    { config, lib, ... }:
    {
      options.my.desktop.niri.laneFont.enable =
        lib.mkEnableOption "the clock's font on the bar's lane pills (patches noctalia-shell)";

      config = lib.mkIf config.my.desktop.niri.laneFont.enable {
        nixpkgs.overlays = [
          (_final: prev: {
            noctalia-shell = prev.noctalia-shell.overrideAttrs (old: {
              patches = (old.patches or [ ]) ++ [ ./lane-pill-font.patch ];
            });
          })
        ];
      };
    };
}
