# Mosh (mobile shell). Roaming-friendly SSH replacement for interactive sessions: it
# survives suspend, IP changes, and high latency by running over UDP with local echo.
# Pairs with Tailscale (network/tailscale.nix): Tailscale provides the private path to
# the host, mosh provides the durable session on top of it.
#
# Enabled per host with my.network.mosh.enable (mirrors the tailscale toggle). You still
# authenticate over SSH first; mosh then hands the session to its UDP datagram protocol.
{
  flake.modules.nixos.mosh =
    { config, lib, ... }:
    let
      cfg = config.my.network.mosh;
    in
    {
      options.my.network.mosh.enable =
        lib.mkEnableOption "Mosh server (roaming-resilient interactive shell over UDP)";

      config = lib.mkIf cfg.enable {
        # Installs the mosh-server and opens its UDP port range (60000-61000) in the
        # firewall so incoming sessions can connect.
        programs.mosh.enable = true;
      };
    };
}
