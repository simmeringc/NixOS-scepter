# Tailscale mesh VPN (WireGuard). System service, enabled per host with
# my.network.tailscale.enable (mirrors the nvidia my.* toggle pattern).
#
# This installs and runs tailscaled and puts the `tailscale` CLI on PATH. It does not
# log the machine in: that is a one-time interactive step, run after the rebuild:
#   sudo tailscale up
# Re-auth and node identity then persist in /var/lib/tailscale across reboots.
{
  flake.modules.nixos.tailscale =
    { config, lib, ... }:
    let
      cfg = config.my.network.tailscale;
    in
    {
      options.my.network.tailscale.enable =
        lib.mkEnableOption "Tailscale mesh VPN (tailscaled daemon + CLI)";

      config = lib.mkIf cfg.enable {
        services.tailscale = {
          enable = true;
          # Open the firewall for the WireGuard UDP port so peers can reach this node.
          openFirewall = true;
          # "client" is enough to join the tailnet. Switch to "both" (and run
          # `tailscale up --advertise-exit-node` / `--advertise-routes=...`) only if this
          # host should serve as an exit node or subnet router.
          useRoutingFeatures = "client";
          # Tailscale SSH on, applied by `tailscale set` at every daemon start, so it
          # survives a reinstall and a re-registration without anyone remembering
          # `--ssh` on the up command. This is what let the Mac drive the whole of the
          # 2026-09-03 reinstall's Part 5 as root with no key and no password
          # (subsystems/portability/2026-09-03_root-reinstall.md). extraUpFlags would
          # not do: the module only passes those to its auth-key autoconnect, which is
          # not used here.
          extraSetFlags = [ "--ssh" ];
        };

        # Trust the tailscale interface so tailnet peers are not blocked by the host
        # firewall, while the rest of the firewall stays strict.
        networking.firewall.trustedInterfaces = [ "tailscale0" ];
      };
    };
}
