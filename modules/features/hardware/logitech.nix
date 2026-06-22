# Logitech wireless device support. Enable per host with my.hardware.logitech.enable.
#
# Adds the udev rules for Logitech Unifying / Bolt USB receivers and installs Solaar, the
# Linux manager for Logitech devices: battery level, button/gesture remapping, DPI, and
# pairing extra devices to a receiver. Solaar drives the MX Master whether it is connected
# over the Bolt/Unifying dongle or over Bluetooth (see hardware/bluetooth.nix), so this and
# bluetooth.nix are complementary, not either/or.
{
  flake.modules.nixos.logitech =
    { config, lib, ... }:
    let
      cfg = config.my.hardware.logitech;
    in
    {
      options.my.hardware.logitech.enable =
        lib.mkEnableOption "Logitech device support (receiver udev rules + Solaar)";

      config = lib.mkIf cfg.enable {
        hardware.logitech.wireless = {
          enable = true; # receiver udev rules + ltunify
          enableGraphical = true; # Solaar GUI
        };
      };
    };
}
