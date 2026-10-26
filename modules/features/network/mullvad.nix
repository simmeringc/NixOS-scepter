# Mullvad VPN. The daemon and CLI are system-wide because the tunnel is. The
# desktop app is the Home Manager half: a user app does not have to be installed
# system-wide to talk to the daemon.
#
# The account number is a credential. Login is a one-time `mullvad account login`;
# the key lives in /var/lib/mullvad-vpn. The daemon starts disconnected.
#
# Do not enable early boot blocking. It drops every packet until the daemon's
# firewall is up, and this host runs a tailnet and local services beside the VPN.
# subsystems/network/2026-10-25_mullvad.md
{
  flake.modules.nixos.mullvad =
    { config, lib, ... }:
    let
      cfg = config.my.network.mullvad;
    in
    {
      options.my.network.mullvad.enable = lib.mkEnableOption "Mullvad VPN daemon and CLI";

      config = lib.mkIf cfg.enable {
        services.mullvad-vpn = {
          enable = true;
          # Default is a setuid-root mullvad-exclude. Nothing here launches a
          # program outside the tunnel, and that helper is the class of tool
          # subsystems/security/plans/2026-08-08_endpoint-security-plan.md declines.
          enableExcludeWrapper = false;
        };

        # nixpkgs turns systemd-resolved on with mkDefault, which replaces
        # resolvconf. This host already uses resolvconf, and tailscaled is its
        # exclusive owner (network/tailscale.nix). A plain false outranks the
        # mkDefault. The mullvad module puts resolvconf on the daemon's path
        # when it is enabled, so tunnel DNS still has a writer.
        services.resolved.enable = false;
      };
    };

  flake.modules.homeManager.mullvad =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      # `or false` on both: hosts/home.nix stubs osConfig with roles only, and a
      # bare access breaks `home-manager switch --flake ~/nixos#simmeringc`.
      config =
        lib.mkIf ((osConfig.my.network.mullvad.enable or false) && (osConfig.my.roles.graphical or false))
          {
            home.packages = [ pkgs.mullvad-vpn ];
          };
    };
}
