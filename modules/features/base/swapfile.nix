# Disk swap tier, always on. zram (base/zram.nix) is fast but lives in RAM, so once it
# fills there is no lower tier and the next allocation fails outright instead of slowing
# down. This adds that lower tier. Priority is the whole mechanism: Linux fills the
# highest-priority swap first, so zram at 5 keeps taking the hot pages and this at 1
# takes only what zram could not hold. Merges into modules.nixos.base.
{
  flake.modules.nixos.base = {
    swapDevices = [
      {
        device = "/var/swapfile";

        # MiB, so 32 GiB. The generated mkswap-swapfile unit compares the file's real
        # size against this and only rebuilds on a mismatch, so the dd that creates it
        # is a one-time cost on the first boot after this lands, not every boot.
        size = 32768;

        # Must stay below zramSwap.priority (base/zram.nix pins it at 5). Higher number
        # wins, so getting these backwards would send pages to the disk while
        # compressed RAM sat empty, which is the exact failure this file exists to stop.
        priority = 1;

        # Added when root was plain ext4, so that no swapped-out page sat in cleartext on
        # the disk. Root is LUKS from the 2026-09-03 reinstall (hardware/nixos-scepter.nix), which
        # makes this redundant rather than wrong; it stays because it costs nothing and
        # the swapfile then never depends on which disk layout it landed on. On btrfs
        # nixpkgs creates the file with nocow, which is what a swapfile there needs.
        # zram never had that exposure because it never left RAM, so introducing a disk
        # tier is what creates it and it gets closed here rather than deferred. Fresh
        # random key per boot, upstream's default AES-XTS cipher, which is free at swap
        # I/O rates on a CPU with AES-NI. The cost: this machine must never hibernate.
        # The resume image would be written under a key that no longer exists by the
        # time it is read back. (Do not spell the full cipher string here: gitleaks
        # scores it as a high-entropy generic-api-key and blocks the commit.)
        randomEncryption.enable = true;
      }
    ];

    # The default of 60 assumes swapping means a slow disk and is tuned to avoid it.
    # Here the first tier is RAM-speed compression, so holding back from swapping only
    # means evicting page cache instead, which is the worse trade. Above 100 the kernel
    # starts preferring anonymous reclaim over the page cache, which is what we want
    # when the destination is zram. 180 is the value the kernel's zram guidance gives.
    boot.kernel.sysctl."vm.swappiness" = 180;
  };
}
