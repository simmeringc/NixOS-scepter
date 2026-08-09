# Networking baseline. Hostname is host-specific (set in the host file).
# NetworkManager is the default stack via mkDefault, not a mandate: a future
# headless host can pick systemd-networkd with a plain assignment instead of
# needing mkForce. Every current host wants NM, so behavior is unchanged.
{
  flake.modules.nixos.base =
    { lib, ... }:
    {
      networking.networkmanager.enable = lib.mkDefault true;
    };
}
