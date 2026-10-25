# Mullvad VPN: official daemon, CLI and desktop app. The account number is a
# credential, so login stays a one-time `mullvad account login` and the key
# lives in /var/lib/mullvad-vpn. The daemon starts disconnected.
#
# Early boot blocking stays off. It drops every packet until the daemon's
# firewall is up, and this host already runs a tailnet and local services
# beside the VPN. The nixpkgs module turns systemd-resolved on; tunnel DNS
# does not apply without it.
#
# Linux split tunneling is per process, not a saved app list, so tailscaled
# is not excluded here. While the tunnel is up, its traffic goes through
# Mullvad unless that process was started with the setuid `mullvad-exclude`
# wrapper, which stays at the module default for that reason.
# subsystems/network/2026-10-25_mullvad.md
{
  flake.modules.nixos.mullvad =
    { config, lib, ... }:
    let
      cfg = config.my.network.mullvad;
    in
    {
      options.my.network.mullvad.enable = lib.mkEnableOption "Mullvad VPN (daemon, CLI, and desktop app)";

      config = lib.mkIf cfg.enable {
        services.mullvad-vpn = {
          enable = true;
          # The GUI is a separate package from the daemon. Leave `package` at
          # the module default (pkgs.mullvad); pointing it at pkgs.mullvad-vpn
          # fails the module's assertion because that package has no daemon.
          gui.enable = true;
          # Pinned, not omitted: the default is false, and flipping it on
          # drops all traffic at boot on a host whose network is not Mullvad-only.
          enableEarlyBootBlocking = false;
        };
      };
    };
}
