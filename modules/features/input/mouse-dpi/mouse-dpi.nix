# Equal pointer speed across mice, by declaring each mouse's hardware DPI to libinput.
#
# Two mice on one machine feel different because they resolve motion differently: a 1600 DPI
# gaming mouse emits 1.6x the counts of a 1000 DPI office mouse over the same desk distance.
# libinput corrects for this, but only for mice that declare a DPI, and almost none do (no
# standard HID report carries it). Undeclared mice are ASSUMED to be 1000 DPI, so a faster
# sensor simply reads as a faster pointer and no compositor-level speed setting can separate
# them: niri's `input { mouse { accel-speed } }` is one global knob for every mouse at once.
#
# Declaring the real DPI here fixes it at the right layer. udev's hwdb tags the device, libinput
# divides motion by the declared DPI, and every mouse lands on the same normalized scale before
# any acceleration curve runs. That is below the compositor, so it holds for niri, X11 apps
# through Xwayland, and games, with one number per mouse and no per-app tuning.
#
# The DPI values are MEASURED, not read off a spec sheet, because the sheet lists the sensor's
# maximum while the mouse ships on some middle stage of its DPI button. Two tools are installed
# for that, and they answer different questions:
#
#   measure-mouse-dpi  (measure-mouse-dpi.py, beside this file) reports the RATIO between mice.
#                      Drag them the same span and it prints the entries to declare. The ratio
#                      is all that equalizing feel needs, so this is the one to reach for.
#   mouse-dpi-tool     (libevdev) reports one mouse's ABSOLUTE dpi against a physical inch, and
#                      is what libinput's own documentation names for the job. Needed when the
#                      true number matters rather than the ratio, e.g. computing eDPI for a game.
#
# A matching ratio does NOT confirm either absolute value: scaling every entry in the table by the
# same factor leaves the feel identical, because libinput only ever divides by these numbers.
#
# Landmines:
#   - The match string is exact and fails SILENTLY when wrong. It is built by udev's
#     70-mouse.rules as `mouse:<bus>:v<vendor>p<product>:name:<name>:*`, where bus is usb or
#     bluetooth and vendor/product are the lowercase 4-digit hex in the device's sysfs id/
#     directory. Read them off the hardware, never guess them.
#   - hwdb is applied when a device appears, so a rebuild alone changes nothing for a mouse that
#     is already plugged in. Replug it (or re-pair over Bluetooth) to pick the new value up.
#
# nixos-class: hwdb is system-wide udev data, and the pointer stack reads it before any user
# session exists. Host-opt-in via my.input.mouseDpi, which is where the per-mouse table lives:
# which mice are attached is a fact about the machine, not about this feature.
{
  flake.modules.nixos.mouse-dpi =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.input.mouseDpi;

      # One hwdb stanza per mouse. The property line MUST be indented by one space; that is how
      # hwdb separates a match line from the properties it assigns.
      stanza = name: d: ''
        mouse:${d.bus}:v${d.vendor}p${d.product}:name:${name}:*
         MOUSE_DPI=${toString d.dpi}
      '';

      # Wrapped rather than inlined so the calibration procedure ships as a real command next to
      # the table it feeds, instead of as a comment nobody can run.
      measureMouseDpi = pkgs.writeShellApplication {
        name = "measure-mouse-dpi";
        runtimeInputs = [ pkgs.python3 ];
        text = ''
          exec python3 ${./measure-mouse-dpi.py} "$@"
        '';
      };

      # Just the one tool, not all of libevdev: the package also carries C headers and two
      # unrelated utilities that have no business on a system PATH. The symlink still resolves
      # its libraries through the binary's RPATH, which points into the store.
      mouseDpiTool = pkgs.runCommand "mouse-dpi-tool" { } ''
        mkdir -p $out/bin
        ln -s ${pkgs.libevdev}/bin/mouse-dpi-tool $out/bin/mouse-dpi-tool
      '';

      hidAccessDevices = lib.filterAttrs (_: d: d.allowHidAccess) cfg.devices;

      # `uaccess` hands the ACL to whoever is physically logged in, rather than opening the node
      # to a group forever, so access follows the session in and out. idVendor/idProduct live on
      # the USB device several levels above the hidraw node, hence ATTRS (which walks up) and not
      # ATTR (which does not).
      #
      # The 60- prefix is load-bearing. systemd's 73-seat-late.rules is what turns the uaccess tag
      # into an actual ACL, so a rule numbered above it sets a tag nothing ever reads. This is
      # also why it ships as a udev package instead of services.udev.extraRules, which lands in
      # 99-local.rules and would be far too late.
      hidAccessRules = pkgs.writeTextFile {
        name = "mouse-dpi-hidraw-uaccess";
        destination = "/etc/udev/rules.d/60-mouse-dpi-hidraw.rules";
        text = lib.concatStrings (
          lib.mapAttrsToList (name: d: ''
            # ${name}
            KERNEL=="hidraw*", SUBSYSTEM=="hidraw", ATTRS{idVendor}=="${d.vendor}", ATTRS{idProduct}=="${d.product}", TAG+="uaccess"
          '') hidAccessDevices
        );
      };
    in
    {
      options.my.input.mouseDpi = {
        enable = lib.mkEnableOption "normalizing pointer speed across mice by declaring each mouse's DPI to libinput";

        devices = lib.mkOption {
          type = lib.types.attrsOf (
            lib.types.submodule {
              options = {
                bus = lib.mkOption {
                  type = lib.types.enum [
                    "usb"
                    "bluetooth"
                  ];
                  description = "Transport the mouse is attached over, as udev reports it in ID_BUS.";
                };
                vendor = lib.mkOption {
                  type = lib.types.strMatching "[0-9a-f]{4}";
                  description = "USB/Bluetooth vendor ID, lowercase 4-digit hex (the device's sysfs id/vendor).";
                };
                product = lib.mkOption {
                  type = lib.types.strMatching "[0-9a-f]{4}";
                  description = "USB/Bluetooth product ID, lowercase 4-digit hex (the device's sysfs id/product).";
                };
                allowHidAccess = lib.mkOption {
                  type = lib.types.bool;
                  default = false;
                  description = ''
                    Grant the logged-in user read/write on this device's raw HID nodes, so a vendor
                    configurator can reach its firmware to read or change on-board settings like DPI.
                    These are root-only by default, which is why such a configurator otherwise fails
                    to see the device at all.

                    Only needed for USB. Bluetooth HID already gets the same access from systemd's
                    own rules, so leave it off there rather than adding a rule that cannot match.
                  '';
                };
                dpi = lib.mkOption {
                  type = lib.types.ints.positive;
                  description = ''
                    Measured counts per inch. Mice are normalized against each other, so what matters
                    is that these are in the right RATIO, not that either is absolutely correct: doubling
                    both changes nothing. A mouse that feels too fast has a DPI higher than declared here.
                  '';
                };
              };
            }
          );
          default = { };
          # Keyed by the kernel's device name (sysfs `name`), because that name is also part of the
          # hwdb match, so the attribute name is load-bearing rather than a label.
          description = "Mice to declare a DPI for, keyed by their exact kernel device name.";
        };
      };

      config = lib.mkIf cfg.enable {
        services.udev.extraHwdb = lib.concatStringsSep "\n" (lib.mapAttrsToList stanza cfg.devices);

        # Both read /dev/input/event* directly, which the `input` group already grants, so
        # neither needs privilege of its own.
        environment.systemPackages = [
          measureMouseDpi
          mouseDpiTool
        ];

        services.udev.packages = lib.optional (hidAccessDevices != { }) hidAccessRules;
      };
    };
}
