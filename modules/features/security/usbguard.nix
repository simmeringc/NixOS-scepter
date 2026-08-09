# USBGuard: USB device allowlist (endpoint security plan Part 1, Layer 6 / Phase 5).
# A device not on the allowlist never enumerates, which defeats BadUSB (the charger,
# cable, or stick that claims to be a keyboard and types commands). Power needs no
# enumeration, so honest charging is unaffected. This machine travels, so it is in the
# threat model.
#
# The known failure mode is locking your own keyboard out, so enabling is a GRADUATED
# sequence, not a toggle, encoded as `my.security.usbguard.mode`:
#
#   "observe"    implicitPolicyTarget=allow, presentDevicePolicy=allow
#                Nothing is ever blocked. Rules are present and matched so you can verify
#                coverage with `usbguard list-devices`. Zero risk. START HERE.
#   "block-soak" implicitPolicyTarget=block, presentDevicePolicy=allow
#                New devices are blocked, but anything present at boot is always allowed,
#                so a dead keyboard at login is impossible. Run ~a week.
#   "block"      implicitPolicyTarget=block, presentDevicePolicy=apply-policy
#                Endgame: even a device present at boot must match a rule ("was plugged in
#                while the machine was off" is the hotel-room attack).
#
# The allowlist below was generated with `usbguard generate-policy -P` (no port binding,
# so devices work in any port) on 2026-08-08. REGENERATE it on the actual travel hardware
# before advancing past "observe": run `sudo usbguard generate-policy -P`, paste here.
# USBGuard is not in the initrd, so the keyboard still types the LUKS PIN at early boot.
{
  flake.modules.nixos.usbguard =
    { config, lib, ... }:
    let
      cfg = config.my.security.usbguard;
      policies = {
        observe = {
          implicitPolicyTarget = "allow";
          presentDevicePolicy = "allow";
        };
        "block-soak" = {
          implicitPolicyTarget = "block";
          presentDevicePolicy = "allow";
        };
        block = {
          implicitPolicyTarget = "block";
          presentDevicePolicy = "apply-policy";
        };
      };
      p = policies.${cfg.mode};
    in
    {
      options.my.security.usbguard = {
        enable = lib.mkEnableOption "USBGuard USB device allowlist";
        mode = lib.mkOption {
          type = lib.types.enum [
            "observe"
            "block-soak"
            "block"
          ];
          default = "observe";
          description = "Enforcement stage (see file header): observe -> block-soak -> block. Advance one at a time, verifying peripherals at each.";
        };
      };

      config = lib.mkIf cfg.enable {
        services.usbguard = {
          enable = true;
          inherit (p) implicitPolicyTarget presentDevicePolicy;
          # Let the user drive the daemon (allow-device, list-devices) without sudo.
          IPCAllowedUsers = [
            "root"
            "simmeringc"
          ];
          # Generated allowlist (see header). Immutable at runtime (NixOS-managed), so a
          # temporary allow is a CLI command that evaporates at reboot and a permanent one
          # is an edit here. Hashes pin device identity; the onboard Bluetooth controller
          # (0489:e10a) is the MX Master's path and must stay.
          rules = ''
            allow id 1d6b:0002 serial "0000:0d:00.0" name "xHCI Host Controller" hash "4JN/q7j8G1v5ObPqMaeG524CpKYR/flBUJppBD9zoks=" parent-hash "XCeA/D2pPsuQIgAvSQGRwj/I89aUZMPP9PoMgoDSrG8=" with-interface 09:00:00 with-connect-type ""
            allow id 1d6b:0003 serial "0000:0d:00.0" name "xHCI Host Controller" hash "bj/3p0I41f7Yj5NrIAm/W5nmBet0wdSJACHsmZvZDNc=" parent-hash "XCeA/D2pPsuQIgAvSQGRwj/I89aUZMPP9PoMgoDSrG8=" with-interface 09:00:00 with-connect-type ""
            allow id 1d6b:0002 serial "0000:10:00.3" name "xHCI Host Controller" hash "spXf74c6GRT9kkTZ8icalHbMAKAhrW5IMrGIPAnMZYg=" parent-hash "C7w8+dXusXjmIQ79tki8c5g4ts88Z1v1bOdg1pbCw7I=" with-interface 09:00:00 with-connect-type ""
            allow id 1d6b:0003 serial "0000:10:00.3" name "xHCI Host Controller" hash "8GRc7BZI3g5Ru7Mdvl2CsjHmg9DiaLUzSZHOnrufgN0=" parent-hash "C7w8+dXusXjmIQ79tki8c5g4ts88Z1v1bOdg1pbCw7I=" with-interface 09:00:00 with-connect-type ""
            allow id 1d6b:0002 serial "0000:10:00.4" name "xHCI Host Controller" hash "s1W5eztsNU/O5sPq80P1am7X50w8TfxzsFQ1tUaMmeQ=" parent-hash "a2ss1iVP1tJ8v1c2i45ALw2xfpvY3lpXjN3pr0VcGOU=" with-interface 09:00:00 with-connect-type ""
            allow id 1d6b:0003 serial "0000:10:00.4" name "xHCI Host Controller" hash "l5qPex23mD/6WYLpQnFwCb9V1/OQEPvxiDhTpk0u4vY=" parent-hash "a2ss1iVP1tJ8v1c2i45ALw2xfpvY3lpXjN3pr0VcGOU=" with-interface 09:00:00 with-connect-type ""
            allow id 1d6b:0002 serial "0000:11:00.0" name "xHCI Host Controller" hash "f/QFz6zy4/nnYRAuNrbaSKNPd7ES8tqKxYAanhfNADg=" parent-hash "624EGwtNRhn3LC7A+1qhT9ezoYyvHOYx8QbW9lJj35c=" with-interface 09:00:00 with-connect-type ""
            allow id 05e3:0608 serial "" name "USB2.0 Hub" hash "5uYwceHbvuBGAzUuLBS+ZQi9HzXT0tA6gPM3aE6l+PU=" parent-hash "f/QFz6zy4/nnYRAuNrbaSKNPd7ES8tqKxYAanhfNADg=" with-interface 09:00:00 with-connect-type "hotplug"
            allow id 0489:e10a serial "" name "" hash "sZRSqq5QYIcy9J6EnVTAL5frX6pZlmzKE5HGk6ElIi0=" parent-hash "4JN/q7j8G1v5ObPqMaeG524CpKYR/flBUJppBD9zoks=" with-interface { e0:01:01 e0:01:01 e0:01:01 e0:01:01 e0:01:01 e0:01:01 e0:01:01 e0:01:01 e0:01:01 } with-connect-type "unknown"
            allow id 0db0:0076 serial "7E5624092002" name "MYSTIC LIGHT" hash "hpRT6W6kaurqyJUHWGpdyQf4WnwD+6fXyIyYuvlBgyU=" parent-hash "4JN/q7j8G1v5ObPqMaeG524CpKYR/flBUJppBD9zoks=" with-interface 03:00:00 with-connect-type "unknown"
            allow id 19f5:1028 serial "NuPhy Keybord 0720" name "Air75 V3" hash "zmr3o1PPqyF116diKXHCx7a8a/6F3SeEL6qBTfYnCTo=" parent-hash "5uYwceHbvuBGAzUuLBS+ZQi9HzXT0tA6gPM3aE6l+PU=" with-interface { 03:01:01 03:01:01 03:00:00 03:00:00 } with-connect-type "unknown"
            allow id 3554:f522 serial "" name "Teevo Terra Pro" hash "O76v8l3yjEZ82ajNwhvOs9XBFP82fTdwhaFpNEYvWrI=" parent-hash "5uYwceHbvuBGAzUuLBS+ZQi9HzXT0tA6gPM3aE6l+PU=" with-interface { 03:01:01 03:00:00 03:01:02 } with-connect-type "unknown"
          '';
        };
      };
    };
}
