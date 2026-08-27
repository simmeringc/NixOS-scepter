# Device-level power saving off where it only costs latency. The device half of
# my.power.performance.enable (performance.nix owns the CPU/profile half).
#
# power-profiles-daemon's "performance" profile only steers the CPU (amd_pstate EPP and
# the platform profile). Every knob below is a kernel or driver default that ppd never
# touches, each trading latency for watts, which is the wrong trade on a wall-powered
# workstation. One of them corrupted real work: the HDA codec (ALC897) powers down after
# 10 idle seconds (CONFIG_SND_HDA_POWER_SAVE_DEFAULT=10) and its mic ADC delivers
# full-scale rail garbage for several seconds while waking, so short voxtype takes that
# started against a cold codec transcribed to "" (diagnosed live: a cold-codec
# capture was RMS-pegged at 32768 for its whole 2.8s, and a take right after still
# carried a decaying DC tail; the retry always worked because the codec was awake by
# then).
#
# Kernel params rather than modprobe.d: they reach built-in and loadable modules alike,
# and the whole policy is auditable in one place, /proc/cmdline. They apply from the
# next boot.
{
  flake.modules.nixos.power =
    { config, lib, ... }:
    {
      config = lib.mkIf config.my.power.performance.enable {
        boot.kernelParams = [
          # Codec never idles off; also kills the ALC897 pop on playback start.
          "snd_hda_intel.power_save=0"
          # Keep the HDA controller out of PCI runtime PM (it follows the codec).
          "snd_hda_intel.power_save_controller=N"
          # NVMe APST is deliberately LEFT ON (kernel default): its wake latency is
          # microseconds and cool idle is kind to NAND. Same reasoning keeps PCI
          # runtime PM at defaults below.
          # USB autosuspend off for every device enumerated from now on.
          "usbcore.autosuspend=-1"
        ];

        # What the params cannot express: per-device sysfs policy, asserted on add so
        # it covers hotplug too. TEST guards skip devices without the attribute.
        services.udev.extraRules = ''
          # SATA link power management to full performance. Linux does not actually
          # arrive with LPM on here: the only in-tree default is
          # CONFIG_SATA_MOBILE_LPM_POLICY=3, which libata applies to MOBILE AHCI
          # controllers, and this desktop B850 controller is not one, so every port
          # starts at ATA_LPM_UNKNOWN ("keep_firmware_settings"). The rule is therefore
          # insurance against firmware that hands over with DIPM already on, not a
          # counter to an active kernel default; an earlier revision of this comment
          # named a CONFIG_SATA_LPM_POLICY this kernel does not have and is retracted.
          # Link PHY only, no thermal story: spin-down/APM is drive firmware, untouched
          # here.
          #
          # Verified 2026-08-27 on the live machine: ata1-ata4 (host0-host3, the four
          # wired connectors, sda the 4 TB vault among them) all read max_performance,
          # so the rule lands everywhere a drive can be. ata5/ata6 (host4/host5) have
          # no device attached, the port does not implement LPM, and the kernel answers
          # EOPNOTSUPP -- two "Failed to write max_performance" udev errors per boot, on
          # ports that could not have done LPM anyway. Whether the board wires
          # connectors to those two at all was not checked and does not change the
          # outcome. Left as-is on purpose:
          # TEST cannot see port capability (the attribute file exists on all six), and
          # any match narrow enough to silence those two would risk skipping a real port.
          ACTION=="add", SUBSYSTEM=="scsi_host", KERNEL=="host*", TEST=="link_power_management_policy", ATTR{link_power_management_policy}="max_performance"
          # No blanket PCI runtime-PM pin: the one device it ever hurt (HDA) has its
          # dedicated param above, and a blanket "on" would sweep in the NVMe
          # controllers, working against APST keeping the drives cool.
          # Belt over usbcore.autosuspend: pin every USB device on, whatever set it.
          ACTION=="add", SUBSYSTEM=="usb", TEST=="power/control", ATTR{power/control}="on"
        '';
      };
    };
}
