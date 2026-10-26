# 2026-10-25_vpn-operations.md: commercial VPNs beside the tailnet

_Written 2026-10-25. This file owns the rules every commercial VPN on this host follows
and how two of them share it. Each provider keeps its own record for its specifics:
Mullvad is `subsystems/network/2026-10-25_mullvad.md`. The tailnet itself is
`subsystems/network/2026-09-03_tailnet-and-tailcat.md`._

_**Status 2026-10-25.** Mullvad is live: `modules/features/network/mullvad.nix`, daemon
running and disconnected until `mullvad account login`. Proton VPN (free tier) is being
added by another session. Its module will be `modules/features/network/proton.nix` and its
record `subsystems/network/2026-10-25_proton.md`. Amend this block when they land._

## The rules

Every provider is one file in `modules/features/network/`, gated by
`my.network.<provider>.enable` and enabled in `modules/hosts/nixos-scepter.nix`.

1. **One tunnel at a time.** Each client rewrites routes and firewall rules for itself.
   Disconnect one before connecting the other. A kill switch (Mullvad lockdown mode,
   Proton's kill switch) blocks all traffic while its own tunnel is down, so either one
   left on also blocks the other provider. Keep both off until a login has succeeded.
2. **resolvconf stays, tailscaled owns it.** No provider may turn on systemd-resolved,
   and a module that defaults it on gets a plain `services.resolved.enable = false`.
   Swapping the resolver once cost public DNS on this host. The recovery and the
   pre-start republish live in `network/tailscale.nix`. Check after any rebuild that
   touches a VPN:
   ```
   systemctl is-active systemd-resolved   # inactive
   systemctl is-active resolvconf         # active
   getent hosts mullvad.net               # resolves
   tailscale status                       # peers listed
   ```
3. **No setuid helpers, no early boot blocking.** Split-tunnel wrappers are setuid-root,
   which `subsystems/security/plans/2026-08-08_endpoint-security-plan.md` declines.
   Boot-time blocking would cut the tailnet, Syncthing, Sunshine and Immich until a
   tunnel is up.
4. **System half and user half.** A daemon or system service goes in the NixOS module.
   A GUI goes in the Home Manager half of the same file, because a user app does not
   need a system-wide install to drive a system service.
5. **Credentials stay out of the repo.** Account numbers, logins and keys are entered
   once at runtime and live in the client's own state. None of them survive a root wipe.
6. **The tailnet rides inside the tunnel.** While a VPN is connected, tailscaled's
   traffic goes through it. A provider's "allow LAN" setting covers RFC1918 ranges, not
   the tailnet's `100.64.0.0/10`. Tailnet peers still connect through DERP relays, so
   check `tailscale status` after connecting.

## Mullvad

Daemon and CLI system-wide, GUI in the user profile, systemd-resolved forced off, setuid
`mullvad-exclude` off, early boot blocking off. Details and the login steps are in its
own record.

## Proton VPN

The app is the Home Manager half and builds its tunnels as NetworkManager connections.
The NixOS half is only the OpenVPN plugin it needs. How it meets the rules:

- Rule 1: the kill switch stays off. It is a NetworkManager connection named
  `pvpn-killswitch`, and a failed handshake can leave it as the default route.
  Deactivate it to get the normal route back.
- Rule 2: Proton publishes DNS through NetworkManager. The republish before tailscaled
  starts does not cover a Proton connect. If public DNS fails after a Proton session,
  disconnect Proton before touching `/etc/resolv.conf`.
- Rule 3: `proton-vpn-daemon`, the privileged eBPF split-tunnel helper, is not installed.
