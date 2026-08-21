# Compressed in-RAM swap, always on. Under memory pressure, pages compress into a
# RAM-backed zram device instead of grinding against the disk, which delays or
# avoids the thrash zone entirely. Interplay, documented on purpose: this is the
# second line of defense (headroom), the ram-alert notifier is the first (a human
# warning at 10%), the disk swapfile behind it is the third (base/swapfile.nix),
# and earlyoom is the last (kill at ~4%); zram existing is also what gives
# earlyoom's freeSwapThreshold something real to measure. Merges into
# modules.nixos.base.
{
  flake.modules.nixos.base = {
    zramSwap = {
      enable = true;

      # Uncompressed capacity, as a percentage of RAM, and it is allowed to exceed
      # 100. Deliberately above it: measured compression on this machine's working
      # set is 3.66-3.84x (zstd, sampled twice under real load), so 150% of 30.4 GB
      # is ~45.6 GB of pages held in ~12 GB of actual RAM. That roughly doubles what
      # the box can hold before anything reaches the disk tier, which is the point.
      #
      # This is the one number here that can make things WORSE if it is wrong. The
      # ratio only holds for compressible data (text, code, browser heap). Video
      # buffers, encrypted blobs and game textures compress near 1x, and at 1x this
      # setting would try to spend 45.6 GB of a 30.4 GB machine. If free memory gets
      # worse rather than better after a workload change, check the live ratio with
      #   awk '{print $1/$2}' /sys/block/zram0/mm_stat
      # and walk this back toward 100 (or 50, the upstream default) before looking
      # anywhere else.
      memoryPercent = 150;

      # Upstream default, but pinned rather than inherited: base/swapfile.nix
      # sets its disk tier to 1 against this number, and a silent upstream change
      # here would invert the tiers and start swapping to disk first.
      priority = 5;
    };

    # How many pages the kernel faults in per swap-in. The default of 3 means 8, which
    # is readahead tuned for rotational disks: seeking dominated, so pulling neighbours
    # while the head was parked was free. zram has no seek, so those 7 extra pages are
    # 7 needless decompressions per fault. 0 means fault exactly what was asked for.
    #
    # The trade-off, since this is global and not per-device: readahead genuinely does
    # still help the disk tier, where reading 8 pages costs barely more than 1. zram
    # takes the large majority of swap traffic, so this is net positive, but it is the
    # first thing to revisit if disk-swap reads ever become the bottleneck.
    boot.kernel.sysctl."vm.page-cluster" = 0;
  };
}
