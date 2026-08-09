# Syncthing: peer-to-peer file sync (user service). Runs as a per-user systemd service so
# it can sync files in the user's home, for example the KeePassXC .kdbx database
# (passwords/keepassxc.nix) across desktop and phone with no cloud in the middle.
#
# Cross-layer (README.md §5.3): the daemon is a Home Manager user service, but the
# firewall ports are system config, so both layers live here. Ports: 22000 TCP/UDP carry
# sync traffic; 21027 UDP is LAN discovery. Global discovery and relays are outbound-only
# and need no open port, so sync still works off-LAN (including over Tailscale, whose
# interface is already trusted in network/tailscale.nix) without these; opening them just
# makes same-network sync direct and fast.
#
# Devices and shared folders are paired interactively in the Web UI
# (http://127.0.0.1:8384) and from the phone app. That pairing is app-managed state, not
# declared here (§6.3): device IDs are per-device and not known ahead of time.
#
# Host toggle (my.network.syncthing.enable), like its tailscale/mosh siblings: a sync
# daemon is exactly what a headless host may want, so gating it on the graphical role
# locked it out of the server profile for no reason (fixed 08-08-26; it previously
# rode the workstation profile).
{
  # System layer: open the default Syncthing ports for direct LAN sync. Also declares
  # the toggle, so the HM half below and any host can read it.
  flake.modules.nixos.syncthing =
    { config, lib, ... }:
    {
      options.my.network.syncthing.enable =
        lib.mkEnableOption "Syncthing peer-to-peer file sync (user daemon + LAN sync ports)";

      config = lib.mkIf config.my.network.syncthing.enable {
        networking.firewall.allowedTCPPorts = [ 22000 ];
        networking.firewall.allowedUDPPorts = [
          22000
          21027
        ];
      };
    };

  # User layer: run the Syncthing daemon as the user. Folders/devices added via the Web UI.
  # Reads the toggle via osConfig with the §5.4 `or false` default for the standalone path.
  flake.modules.homeManager.syncthing =
    { osConfig, lib, ... }:
    {
      config = lib.mkIf (osConfig.my.network.syncthing.enable or false) {
        services.syncthing.enable = true;
      };
    };
}
