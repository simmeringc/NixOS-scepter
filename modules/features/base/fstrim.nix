# Weekly SSD TRIM, always on. Tells the NVMe which blocks are free so its garbage
# collection stays ahead of writes; without it sustained write performance degrades
# over months and wear increases. The default weekly interval is the upstream
# recommendation, so only the enable is set. Merges into modules.nixos.base.
{
  flake.modules.nixos.base = {
    services.fstrim.enable = true;
  };
}
