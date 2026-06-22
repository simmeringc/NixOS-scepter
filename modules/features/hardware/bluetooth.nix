# Bluetooth support. Enable per host with my.hardware.bluetooth.enable.
#
# Brings up the BlueZ stack so wireless peripherals (the MX Master mouse, headsets, etc.)
# can pair. No separate manager applet is installed: GNOME (Settings > Bluetooth) and KDE
# (bluedevil) both ship a pairing UI, so blueman is only needed on a bare WM, which this
# host is not.
{
  flake.modules.nixos.bluetooth =
    { config, lib, ... }:
    let
      cfg = config.my.hardware.bluetooth;
    in
    {
      options.my.hardware.bluetooth.enable =
        lib.mkEnableOption "Bluetooth support (BlueZ stack, powered on at boot)";

      config = lib.mkIf cfg.enable {
        hardware.bluetooth = {
          enable = true;
          powerOnBoot = true; # adapter live at boot, so the mouse reconnects without a manual toggle
          # Experimental BlueZ features enable BLE battery-level reporting, which is how the
          # MX Master exposes its battery; without it the percentage never shows up.
          settings.General.Experimental = true;
        };
      };
    };
}
