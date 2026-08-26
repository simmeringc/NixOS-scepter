# GNOME Calculator: the everyday calculator. Basic, advanced, financial and programming
# modes, with unit and currency conversion.
#
# GTK4, and that is why this one and not the more capable qalculate-gtk: the outputs here
# run at scale 1.5 and GTK3 has no fractional scaling, so that app renders blurry.
# qalculate-qt (Qt6, scales correctly) is the fallback if dimensional algebra is ever wanted.
#
# Its own genre folder rather than office/, which is the LibreOffice suite behind
# my.office.enable; a calculator is not part of that suite and must not be gated with it.
#
# Package only; there is no programs.gnome-calculator HM module, and the mode, precision
# and history are state the app rewrites. Gated on the graphical role like loupe; reads it
# via osConfig. See modules/features/profiles/profiles.nix.
{
  flake.modules.homeManager.gnome-calculator =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ pkgs.gnome-calculator ];
      };
    };
}
