# Compressed in-RAM swap, always on. Under memory pressure, pages compress into a
# RAM-backed zram device instead of grinding against the disk, which delays or
# avoids the thrash zone entirely. Interplay, documented on purpose: this is the
# second line of defense (headroom), the ram-alert notifier is the first (a human
# warning at 15%), and earlyoom is the last (kill at ~4%); zram existing is also
# what gives earlyoom's freeSwapThreshold something real to measure. Merges into
# modules.nixos.base.
{
  flake.modules.nixos.base = {
    zramSwap = {
      enable = true;
      # Upstream default (half of RAM as compressed swap capacity), stated
      # explicitly because sizing swap is a decision, not an accident.
      memoryPercent = 50;
    };
  };
}
