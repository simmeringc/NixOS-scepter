# ddcutil: read and set monitor controls (brightness, contrast, RGB gains) over DDC/CI,
# so the panel's own OSD becomes scriptable. Enable per host with my.hardware.ddcutil.enable.
#
# Paired with argyllcms.nix in practice: the colorimeter says what the panel is doing and
# this changes it. Separate files because they are independent tools (README.md §6.2) —
# either works alone.
#
# DDC/CI rides the display cable's I2C side channel, so this needs /dev/i2c-* to exist and
# be reachable by a normal user. hardware.i2c.enable does both: loads i2c-dev and grants
# access to seated local users (plus an "i2c" group). Without it ddcutil finds no displays
# and says so unhelpfully.
#
# LANDMINE: DDC/CI over DisplayPort on the NVIDIA proprietary driver is unreliable and may
# simply not work here — the driver does not always expose a usable I2C bus per output.
# `ddcutil detect` is the test. If it finds nothing, this module is not misconfigured;
# the path is not available, and monitor settings stay a physical-buttons job.
{
  flake.modules.nixos.ddcutil =
    { config, lib, ... }:
    let
      cfg = config.my.hardware.ddcutil;
    in
    {
      options.my.hardware.ddcutil.enable =
        lib.mkEnableOption "ddcutil (DDC/CI monitor control over I2C)";

      config = lib.mkIf cfg.enable {
        hardware.i2c.enable = true;
      };
    };

  flake.modules.homeManager.ddcutil =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      # `or false` keeps the standalone homeConfigurations output evaluating
      # (README.md §5.4: that stub osConfig only defines my.roles).
      config = lib.mkIf (osConfig.my.hardware.ddcutil.enable or false) {
        home.packages = [ pkgs.ddcutil ];
      };
    };
}
