# Device-level power saving off where it only costs latency. The device half of
# my.power.performance.enable (performance.nix owns the CPU/profile half).
#
# power-profiles-daemon's "performance" profile only steers the CPU (amd_pstate EPP and
# the platform profile). Every knob below is a kernel or driver default that ppd never
# touches, each trading latency for watts, which is the wrong trade on a wall-powered
# workstation. One of them corrupted real work: the HDA codec (ALC897) powers down after
# 10 idle seconds (CONFIG_SND_HDA_POWER_SAVE_DEFAULT=10) and its mic ADC delivers
# full-scale rail garbage for several seconds while waking, so short voxtype takes that
# started against a cold codec transcribed to "" (diagnosed 2026-08-18: a cold-codec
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
          # SATA link power management to full performance (kernel default is
          # med_power_with_dipm via CONFIG_SATA_LPM_POLICY). Link PHY only, no
          # thermal story: spin-down/APM is drive firmware, untouched here.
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
