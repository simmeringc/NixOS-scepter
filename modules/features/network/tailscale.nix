# Tailscale mesh VPN (WireGuard). System service, enabled per host with
# my.network.tailscale.enable (mirrors the nvidia my.* toggle pattern).
#
# This installs and runs tailscaled and puts the `tailscale` CLI on PATH. It does not
# log the machine in: that is a one-time interactive step, run after the rebuild:
#   sudo tailscale up
# Re-auth and node identity then persist in /var/lib/tailscale across reboots. The tailnet
# is locked, so a node with a fresh key (every root reinstall) must also be signed from the
# other signing node. What is on the tailnet, what this trusted interface exposes, the
# rejoin procedure, and where tailcat (Tailscale's account-free sibling) does and does not
# fit are subsystems/network/2026-09-03_tailnet-and-tailcat.md.
{
  flake.modules.nixos.tailscale =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.network.tailscale;
      # resolv.conf normally lists only Tailscale's stub. The ISP servers live
      # in NetworkManager's resolvconf key. A start that reads the stub file
      # alone records an empty forwarder list, and public DNS then SERVFAILs.
      dnsPrep = pkgs.writeShellScript "tailscaled-resolvconf-prep" ''
        if awk '$1 == "nameserver" && $2 != "100.100.100.100" && $2 != "fd7a:115c:a1e0::53" { found = 1 } END { exit !found }' /etc/resolv.conf; then
          exit 0
        fi
        key=/run/resolvconf/keys/NetworkManager
        if [ ! -f "$key" ] || ! awk '$1 == "nameserver" { found = 1 } END { exit !found }' "$key"; then
          exit 0
        fi
        resolvconf -d tailscale || true
        resolvconf -u || true
      '';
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
          # Tailscale SSH ON, reasserted by `tailscale set` at every daemon start, so it
          # survives a reinstall and a re-registration. It is the Mac's way in: a root
          # login with no key and no password for whatever the tailnet ACL allows, which
          # is what drove the 2026-09-03 reinstall's Part 5
          # (subsystems/portability/2026-09-03_root-reinstall.md). Decided on 2026-09-03
          # with the exposure stated: sshd is not running, so this is the only remote
          # door; it is exactly as safe as the Mac and the Tailscale account; nothing in
          # the security posture (opensnitch, auditd, the sandboxes) gates an incoming
          # root session. The account half is closed by tailnet lock, which is on (read
          # live 2026-09-03; the "deferred" this line used to say was stale): a compromised
          # Tailscale account cannot add a node, so the nodes that can use this door are the
          # signed ones. extraUpFlags would not do: the module only passes those to its
          # auth-key autoconnect, which is not used here.
          # --operator lets the desktop user drive tailscaled (Taildrop receive, status)
          # without sudo. Set at every daemon start like --ssh, so it survives a reinstall.
          extraSetFlags = [
            "--ssh"
            "--operator=${config.my.user.name}"
          ];
        };

        # Trust the tailscale interface so tailnet peers are not blocked by the host
        # firewall, while the rest of the firewall stays strict.
        networking.firewall.trustedInterfaces = [ "tailscale0" ];

        # Republish NetworkManager before every tailscaled start, and restart
        # tailscaled when that script changes. Do not replace resolvconf with
        # systemd-resolved from another feature: tailscaled is the exclusive
        # owner of resolv.conf on this host.
        systemd.services.tailscaled.restartTriggers = lib.mkIf config.networking.resolvconf.enable [
          dnsPrep
        ];
        systemd.services.tailscaled-resolvconf-prep = lib.mkIf config.networking.resolvconf.enable {
          description = "Republish NetworkManager DNS before tailscaled reads resolv.conf";
          wantedBy = [ "tailscaled.service" ];
          before = [ "tailscaled.service" ];
          after = [ "NetworkManager-wait-online.service" ];
          path = [
            config.networking.resolvconf.package
            pkgs.gawk
          ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = dnsPrep;
          };
        };
      };
    };
}
