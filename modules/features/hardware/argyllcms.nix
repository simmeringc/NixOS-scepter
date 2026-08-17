# ArgyllCMS: display calibration CLI for the Calibrite colorimeter.
# Enable per host with my.hardware.argyllcms.enable.
#
# The CLI (spotread, dispcal, dispread, colprof) is a user tool, so it lands in
# Home Manager. There is no programs.argyllcms module; package-only is the
# starting scaffold (README.md §6.3). Do not load videoLUTs from this tool:
# color correction for this host lives in niri when the sRGB clamp is on.
#
# USB access is a system udev rule, not Argyll's shipped 55-Argyll.rules. Putting
# that package in services.udev.packages does not build: nixpkgs' udev rules check
# greps for IMPORT{program}="<relative path>" WITHOUT skipping comments, and
# 55-Argyll.rules carries a commented-out IMPORT{program}="usb_id --export %p", so
# the check stops with `usb_id is called in udev rules but not installed by udev`.
# Its access grant is GROUP="colord" in any case, a group this host does not have.
# Same uaccess pattern as input/mouse-dpi/ and input/web-configurators.nix: the 60-
# prefix is load-bearing, because systemd's 73-seat-late.rules is what turns the tag
# into a session ACL and a higher number would run after it. Replug the meter after
# a rebuild: udev applies rules when a device appears, not when the system switches.
{
  flake.modules.nixos.argyllcms =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.hardware.argyllcms;

      # Matched by vendor alone, deliberately. 0765 is X-Rite/Calibrite, and every
      # device they ship under it is a color instrument this CLI exists to drive,
      # so naming a product buys nothing. A wrong product ID would fail silently,
      # as a permission error on the first spotread rather than at build time.
      #
      # Resolved 2026-08-16 (results doc §14.2b): the Display Pro HL enumerates as
      # 0765:5020, "X-Rite, Inc. / i1Display3" — the same pair as the pre-HL i1d3,
      # which §14.2 had guessed would differ. So the vendor match turned out to be
      # belt-and-braces rather than the rescue it was written as. Keeping it: it
      # costs nothing and it is why the next instrument needs no code change.
      #
      # ATTR on the usb line, ATTRS on the hidraw one: idVendor lives on the USB
      # device itself, so the hidraw node several levels below needs the form that
      # walks up the chain. Both nodes are tagged because Argyll reaches the i1d3
      # over raw USB, and its HID path is the fallback on some kernels.
      vendor = "0765";
      uaccessRules = pkgs.writeTextFile {
        name = "argyllcms-colorimeter-uaccess";
        destination = "/etc/udev/rules.d/60-argyllcms-colorimeter.rules";
        text = ''
          # X-Rite / Calibrite color instruments (this host: Display Pro HL, an i1d3)
          SUBSYSTEM=="usb", ATTR{idVendor}=="${vendor}", TAG+="uaccess"
          KERNEL=="hidraw*", SUBSYSTEM=="hidraw", ATTRS{idVendor}=="${vendor}", TAG+="uaccess"
        '';
      };
    in
    {
      options.my.hardware.argyllcms.enable =
        lib.mkEnableOption "ArgyllCMS (colorimeter udev access + calibration CLI)";

      config = lib.mkIf cfg.enable {
        services.udev.packages = [ uaccessRules ];
      };
    };

  flake.modules.homeManager.argyllcms =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      # `or false` keeps the standalone homeConfigurations output evaluating
      # (README.md §5.4: that stub osConfig only defines my.roles).
      config = lib.mkIf (osConfig.my.hardware.argyllcms.enable or false) {
        # python3 rides along because the capture and analysis scripts in
        # subsystems/color-management/tools/ are the only way this meter gets
        # driven, and this host ships no interpreter at all otherwise. Found
        # that out mid-session with the sensor already on the panel.
        home.packages = [
          pkgs.argyllcms
          pkgs.python3
        ];
      };
    };
}
