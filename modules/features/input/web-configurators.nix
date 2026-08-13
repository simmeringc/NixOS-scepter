# Launcher entries for peripherals whose settings live in firmware but are only reachable
# through a vendor web page. Opens each in Chrome's app mode, so it gets its own window with
# no tabs or address bar and sits in the launcher next to real applications.
#
# These pages are WebHID, which is why they are Chrome and not Firefox: Firefox implements no
# WebHID at all, and browsers/chrome.nix exists on this machine for exactly that reason.
# Reaching a USB device also needs its raw HID nodes opened to the logged-in user, which is
# input/mouse-dpi/'s allowHidAccess; without it the page loads but finds no device.
#
# Nothing here configures a peripheral. It is a shortcut to the vendor's page, and deleting it
# changes no device setting, because those settings persist in the device's own firmware
# rather than being applied by software at login.
#
# Cross-layer feature in one file (README.md §5.3): the system half declares the option so the
# host can set it beside its other hardware facts, and the user half writes the desktop entries,
# which are user-owned files Home Manager must place.
{
  # System: the option only. The declaration lives here rather than in the Home Manager half
  # because hosts set NixOS options, and which peripherals exist is a fact about the machine.
  flake.modules.nixos.web-configurators =
    { lib, ... }:
    {
      options.my.input.webConfigurators = lib.mkOption {
        type = lib.types.attrsOf (
          lib.types.submodule {
            options = {
              name = lib.mkOption {
                type = lib.types.str;
                description = "Label shown in the launcher.";
              };
              url = lib.mkOption {
                type = lib.types.str;
                description = "The configurator page to open.";
              };
              description = lib.mkOption {
                type = lib.types.str;
                description = "Launcher subtitle, ideally naming the device this configures.";
              };
              icon = lib.mkOption {
                type = lib.types.str;
                default = "preferences-desktop-peripherals";
                description = "Freedesktop icon name.";
              };
            };
          }
        );
        default = { };
        description = "Peripheral configurator web pages to expose as launcher entries.";
      };
    };

  # User: one desktop entry per configurator. Gated on the graphical role, read through
  # osConfig, the same way browsers/chrome.nix gates the browser these entries invoke.
  flake.modules.homeManager.web-configurators =
    { osConfig, lib, ... }:
    let
      cfg = osConfig.my.input.webConfigurators;
    in
    {
      config = lib.mkIf (osConfig.my.roles.graphical && cfg != { }) {
        xdg.desktopEntries = lib.mapAttrs (id: c: {
          inherit (c) name icon;
          comment = c.description;
          # --app strips the browser chrome; --class pins a predictable app-id so niri window
          # rules can match it, instead of the URL-derived one Chrome would otherwise invent.
          exec = "google-chrome-stable --app=${c.url} --class=${id}";
          categories = [
            "Settings"
            "HardwareSettings"
          ];
        }) cfg;
      };
    };
}
