# Proton VPN. The app is the Home Manager half: it logs in as the user and asks
# NetworkManager to build the tunnel. The OpenVPN plugin is the NixOS half,
# because that plugin is what Proton's package declares and NetworkManager
# does not ship it. WireGuard is built into NetworkManager.
#
# Free and paid are the same package. The account decides which servers exist.
# Login happens in the app. The app starts disconnected.
#
# Do not turn the app's kill switch on. It is an extra NetworkManager
# connection that drops every packet while the tunnel is down, and this host
# runs a tailnet and local services beside the VPN.
# subsystems/network/2026-10-25_proton.md
{
  flake.modules.nixos.proton =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.network.proton;
    in
    {
      options.my.network.proton.enable = lib.mkEnableOption "Proton VPN app";

      config = lib.mkIf cfg.enable {
        assertions = [
          {
            assertion = config.networking.networkmanager.enable;
            message = "my.network.proton needs NetworkManager; the app builds its tunnels there.";
          }
        ];

        networking.networkmanager.plugins = [ pkgs.networkmanager-openvpn ];
      };
    };

  flake.modules.homeManager.proton =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    {
      # `or false` on both: hosts/home.nix stubs osConfig with roles only, and a
      # bare access breaks `home-manager switch --flake ~/nixos#simmeringc`.
      config = lib.mkIf (
        (osConfig.my.network.proton.enable or false) && (osConfig.my.roles.graphical or false)
      ) { home.packages = [ pkgs.proton-vpn ]; };
    };
}
