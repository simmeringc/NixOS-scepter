# Networking baseline. Hostname is host-specific (set in the host file).
{
  flake.modules.nixos.base = {
    networking.networkmanager.enable = true;
  };
}
