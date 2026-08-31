# Launcher entries for peripherals whose settings live in firmware but are only reachable
# through a vendor web page. Opens each in Brave's app mode, so it gets its own window with
# no tabs or address bar and sits in the launcher next to real applications.
#
# These pages are WebHID, which is the API Firefox never implemented and the reason a second
# browser was installed here in the first place. That reason is spent: Brave is Chromium and
# implements WebHID too, so these entries name the daily browser (browsers/brave.nix) rather
# than a sidecar kept alive for one API. Chrome answered them until 2026-08-25.
# Reaching a USB device also needs its raw HID nodes opened to the logged-in user: they are
# root-owned by default, so the page loads, enumerates nothing it can open, and reports that
# it cannot reach the device. Set `hid` on an entry to grant that access (input/mouse-dpi/
# carries its own equivalent for the mice, whose DPI it must also declare).
#
# Nothing here configures a peripheral. It is a shortcut to the vendor's page, and deleting it
# changes no device setting, because those settings persist in the device's own firmware
# rather than being applied by software at login.
#
# Cross-layer feature in one file: the system half declares the option so the
# host can set it beside its other hardware facts, and the user half writes the desktop entries,
# which are user-owned files Home Manager must place.
{
  # System: the option only. The declaration lives here rather than in the Home Manager half
  # because hosts set NixOS options, and which peripherals exist is a fact about the machine.
  flake.modules.nixos.web-configurators =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.input.webConfigurators;
      withHid = lib.filterAttrs (_: c: c.hid != null) cfg;
    in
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
              # Without this the launcher entry still works and the page still loads, so a
              # missing hid reads as a broken vendor site rather than a missing permission.
              hid = lib.mkOption {
                type = lib.types.nullOr (
                  lib.types.submodule {
                    options = {
                      vendor = lib.mkOption {
                        type = lib.types.str;
                        description = "USB idVendor, lowercase hex, no 0x (e.g. \"19f5\").";
                      };
                      product = lib.mkOption {
                        type = lib.types.str;
                        description = "USB idProduct, lowercase hex, no 0x (e.g. \"1028\").";
                      };
                    };
                  }
                );
                default = null;
                description = ''
                  USB id of the device this page configures. Set it to open that device's
                  raw HID nodes to the logged-in user, which WebHID needs. Read the pair
                  from /sys/bus/usb/devices/*/{idVendor,idProduct}.
                '';
              };
            };
          }
        );
        default = { };
        description = "Peripheral configurator web pages to expose as launcher entries.";
      };

      # uaccess rather than a group: it grants the ACL to whoever is locally logged in and
      # revokes it on logout, so the permission follows the session instead of persisting.
      # udev applies rules when a device appears, so replug the device after a rebuild.
      #
      # The 60- prefix is load-bearing, for the same reason input/mouse-dpi/ carries one.
      # systemd's 73-seat-late.rules is what turns the uaccess tag into an ACL, so a rule
      # that sets the tag later than 73 sets it on a device nothing will look at again:
      # `udevadm test` shows the tag present and no ACL granted. That rules out
      # services.udev.extraRules, which always lands in 99-local.rules.
      config.services.udev.packages = lib.optional (withHid != { }) (
        pkgs.writeTextFile {
          name = "web-configurators-hidraw-rules";
          destination = "/etc/udev/rules.d/60-web-configurators-hidraw.rules";
          text = lib.concatStringsSep "\n" (
            lib.mapAttrsToList
              (_: c: ''
                # ${c.name}
                KERNEL=="hidraw*", SUBSYSTEM=="hidraw", ATTRS{idVendor}=="${c.hid.vendor}", ATTRS{idProduct}=="${c.hid.product}", TAG+="uaccess"'')
              withHid
          );
        }
      );
    };

  # User: one desktop entry per configurator. Gated on the graphical role, read through
  # osConfig, the same way browsers/brave.nix gates the browser these entries invoke.
  flake.modules.homeManager.web-configurators =
    { osConfig, lib, ... }:
    let
      # `or { }` because the standalone Home Manager entrypoint (hosts/home.nix) injects a
      # stub osConfig carrying only my.roles, so a bare attribute path throws there and takes
      # the whole `home-manager switch --flake ~/nixos#simmeringc` evaluation down with it --
      # the mkIf condition below forces this value unconditionally, so laziness does not save
      # it. Empty is also the right answer standalone: a machine with no NixOS layer declares
      # no configurators, and the condition then gates every entry off. Same defensive read as
      # network/sunshine.nix and services/immich.nix.
      cfg = osConfig.my.input.webConfigurators or { };
    in
    {
      config = lib.mkIf (osConfig.my.roles.graphical && cfg != { }) {
        xdg.desktopEntries = lib.mapAttrs (id: c: {
          inherit (c) name icon;
          comment = c.description;
          # --app strips the browser chrome. --class does NOT pin the app-id, whatever it
          # reads like: it sets the X11 WM_CLASS only, and a Chromium --app window on
          # Wayland is named after the URL -- "brave-" + host + "__" + path + "-" + profile
          # dir. Measured for the Fastmail window on 2026-08-25 (comms/fastmail.nix carries
          # the string). Kept anyway, for XWayland; nothing here matches these windows by
          # app-id, so unlike Fastmail no second string has to move when the browser does.
          #
          # The URL is double-quoted because a desktop entry's Exec key reserves a set of
          # characters that includes '#', and the validator that runs at build time
          # REFUSES the entry rather than warning: the nuphy configurator lives at a
          # fragment path (drive.nuphy.io/v1/#/mode), so an unquoted URL fails the whole
          # home-manager-path derivation and with it every rebuild. Quote it here rather
          # than avoiding fragments in the option, since which URL a vendor uses is not
          # this file's choice to make.
          exec = ''brave --app="${c.url}" --class=${id}'';
          categories = [
            "Settings"
            "HardwareSettings"
          ];
        }) cfg;
      };
    };
}
