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
          # Tailscale SSH OFF, reasserted by `tailscale set` at every daemon start. It is
          # a root login with no key and no password for whatever the tailnet ACL allows,
          # sshd is not running, so this is the only remote door, and nothing in the
          # security posture (opensnitch, auditd, the sandboxes) sees a root SSH session.
          # It earned its place exactly once: the Mac drove the 2026-09-03 reinstall's
          # Part 5 through it (subsystems/portability/2026-09-03_root-reinstall.md). For
          # that window, `sudo tailscale set --ssh` turns it on by hand; the next daemon
          # start turns it back off. extraUpFlags would not do for either direction: the
          # module only passes those to its auth-key autoconnect, which is not used here.
          extraSetFlags = [ "--ssh=false" ];
        };

        # Trust the tailscale interface so tailnet peers are not blocked by the host
        # firewall, while the rest of the firewall stays strict.
        networking.firewall.trustedInterfaces = [ "tailscale0" ];
      };
    };
}
