# Syncthing: peer-to-peer file sync (user service). Runs as a per-user systemd service so
# it can sync files in the user's home, for example the KeePassXC .kdbx database
# (apps/keepassxc.nix) across desktop and phone with no cloud in the middle.
#
# Cross-layer (nixos_readme.md §5.3): the daemon is a Home Manager user service, but the
# firewall ports are system config, so both layers live here. Ports: 22000 TCP/UDP carry
# sync traffic; 21027 UDP is LAN discovery. Global discovery and relays are outbound-only
# and need no open port, so sync still works off-LAN (including over Tailscale, whose
# interface is already trusted in network/tailscale.nix) without these; opening them just
# makes same-network sync direct and fast.
#
# Devices and shared folders are paired interactively in the Web UI
# (http://127.0.0.1:8384) and from the phone app. That pairing is app-managed state, not
# declared here (§6.3): device IDs are per-device and not known ahead of time.
{
  # System layer: open the default Syncthing ports for direct LAN sync.
  flake.modules.nixos.syncthing = {
    networking.firewall.allowedTCPPorts = [ 22000 ];
    networking.firewall.allowedUDPPorts = [
      22000
      21027
    ];
  };

  # User layer: run the Syncthing daemon as the user. Folders/devices added via the Web UI.
  flake.modules.homeManager.syncthing = {
    services.syncthing.enable = true;
  };
}
