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
      # Upstream default (half of RAM as compressed swap capacity), stated
      # explicitly because sizing swap is a decision, not an accident.
      memoryPercent = 50;

      # Upstream default too, but pinned rather than inherited: base/swapfile.nix
      # sets its disk tier to 1 against this number, and a silent upstream change
      # here would invert the tiers and start swapping to disk first.
      priority = 5;
    };
  };
}
