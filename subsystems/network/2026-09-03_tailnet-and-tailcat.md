# 2026-09-03_tailnet-and-tailcat.md: the private network between this box and its peers

_Written 2026-09-03, the day of the root reinstall, as the first record of the network
subsystem. The code is `modules/features/network/`: `tailscale.nix` (the tailnet),
`syncthing.nix` (which rides on it), `mosh.nix` (present, off by decision since 2026-09-04),
`sunshine.nix` (whose own record is `subsystems/remote-desktop/`), `mullvad.nix`,
and `proton.nix` (commercial tunnels, owned by `subsystems/network/2026-10-25_mullvad.md`
and `subsystems/network/2026-10-25_proton.md`; the rules both follow are
`subsystems/network/2026-10-25_vpn-operations.md`). This file owns the tailnet itself: what is on it,
what reaches this machine through it, how the machine gets back on after a reinstall, and
where tailcat, Tailscale's account-free sibling, does and does not fit._

_**Amended 2026-09-15: the Mac is a different node now.** `174-macbook-pro-2024` was
deleted, its signing key `tlpub:a186ab17...` removed from the lock, and the current Mac
(`100.64.0.3`) added as a signer with its own key
`tlpub:2f1be775...`. That node came back from the reinstall as `conners-macbook-pro` and
was renamed **`174-macbook-26`** the same day, and **`macos-lodestar`** on 2026-09-16, which is its name now. Section 3 carries what that exposed: **a reinstall silently drops
signer status while the admin console keeps showing the badge on the dead node.** Every
`174-macbook-pro-2024` below is history; the address, the MagicDNS name and the key all
changed with it._

**Status, 2026-09-03, amended 2026-09-04.** Live, two nodes, both online, direct WireGuard
path on the LAN. Tailnet lock is enabled and this node is signed. Tailscale SSH is on and is
the only remote door; mosh is off by decision (section 7). Key expiry is disabled on this
node (`Self.KeyExpiry: null`, read 2026-09-04); the Mac's still expires 2027-02-13.
Tailcat was evaluated and is not installed: its flake does not build on this machine today
(section 6). Every number in this file was read live on 2026-09-03 with `tailscale status`,
`tailscale debug prefs`, `tailscale dns status` and `tailscale lock status`; re-read them
before trusting a figure.

---

## 1. What the tailnet is here

Tailscale, on the hosted control plane, one account, one tailnet: `tail-example.ts.net`.
The daemon and CLI come from `network/tailscale.nix`, enabled by
`my.network.tailscale.enable` in `hosts/nixos-scepter.nix`. Login is one interactive
`sudo tailscale up` per install; identity then lives in `/var/lib/tailscale/tailscaled.state`
and survives reboots and rebuilds, but not a root wipe (section 4).

| node | address | name | notes |
|---|---|---|---|
| this box | `100.64.0.2` | `nixos-scepter.tail-example.ts.net` | new since the 2026-09-03 reinstall; was `100.64.0.1` before it. Named `nixos` until the 2026-09-16 rename; same node key, so the tailnet lock signature carried over |
| MacBook | `100.64.0.3` | `macos-lodestar.tail-example.ts.net` | the other signing node; the Moonlight, SSH and mic client. Was `100.64.0.4` / `174-macbook-pro-2024` until 2026-09-15, when that node was deleted; briefly `conners-macbook-pro` between the reinstall and the rename, then `174-macbook-26` until 2026-09-16 |

Nothing else is a node. The phone that `services/immich.nix` and `network/syncthing.nix`
describe reaching this machine "over Tailscale" is not on the tailnet as of this writing;
those paths are designed, not exercised (section 5).

**Path.** On the desk the two machines hold a direct WireGuard path
(`direct 10.0.0.2:41641` in `tailscale status`, 1 ms in the mic record). The fallback relay
is the Denver DERP (`Relay: den`). `tailscale ping <peer>` says which is in use.

**Names.** MagicDNS is on tailnet-wide and this node accepts it (`CorpDNS: true`), so
`nixos-scepter` and `macos-lodestar` resolve from either end (`nixos` and `174-macbook-26` until
2026-09-16, when both hosts were renamed), with `tail-example.ts.net` as a
search domain and `ts.net` split-routed to Tailscale's resolver. No other resolvers are
pushed: ordinary DNS stays the system's. Prefer the name over the `100.x` address in
anything that persists (a script default, a client's saved host), because the address
changes with every reinstall and the name does not.

**Routing.** Client only: `useRoutingFeatures = "client"`, no advertised routes, no exit
node offered or used, no tags. This box is a leaf, not a router. Mullvad
(`network/mullvad.nix`) and Proton (`network/proton.nix`) are other tunnels, not
tailnet exit nodes. Connecting either one sends this host's traffic through that
tunnel, tailscaled included. This host ships no `mullvad-exclude` wrapper.

**The firewall model, which is the whole access-control story.** `tailscale0` is in
`networking.firewall.trustedInterfaces`, so the host firewall does not inspect tailnet
traffic at all. Every service that binds `0.0.0.0` with `openFirewall = false` is therefore
tailnet-only: invisible to the LAN and the internet, open to every tailnet node. That is one
rule applied consistently, and it is why none of these modules declares a port:

| service | port | LAN | tailnet | owner |
|---|---|---|---|---|
| Sunshine (stream, web UI) | 47984-48010, TCP and UDP | closed | open | `network/sunshine.nix`, `subsystems/remote-desktop/` |
| Immich | 2283 TCP | closed | open | `services/immich.nix` |
| remote mic (RTP) | 46998 UDP | closed | open | `audio/mic-remote.nix`, `subsystems/remote-desktop/2026-08-25_client-microphone.md` |
| Tailscale SSH | 22, handled inside tailscaled | n/a | ACL-gated | `network/tailscale.nix`, section 2 |
| Syncthing | 22000 TCP/UDP, 21027 UDP | **open** (declared) | open | `network/syncthing.nix` |

The one deliberate exception proves the rule: `media/bgutil-pot.nix` patches its server to
bind loopback precisely because the trusted interface would otherwise let any tailnet node
drive it. Any new service that binds all interfaces needs the same decision made on purpose:
tailnet-only is the default outcome, not a neutral one. The security register's sweep
(`subsystems/security/protocols/2026-08-23_breach-sweep.md`) reads the LAN side of this
table as "sees only syncthing 22000 and the tailnet", which matches.

---

## 2. Remote access: Tailscale SSH

`sshd` does not run on this machine. The only way in from another machine is Tailscale SSH,
served by `tailscaled` itself and switched on by `services.tailscale.extraSetFlags =
[ "--ssh" "--operator=simmeringc" ]`, which the module reasserts at every daemon start so it
survives a reinstall and a re-registration. The operator flag is why the CLI (`tailscale
status`, `tailscale lock status`, Taildrop receive) works for the desktop user without
sudo. Decided 2026-09-03 (three commits that day: on, off, on-decided); the reasoning is in
the module header and in `subsystems/remote-desktop/2026-08-20_drm-master-prevention.md`,
which is where the need came from: a compositor hang with no out-of-band path in.

What has to be true for it to work, in order:

1. `tailscaled` up and the node logged in. If it is down, nothing gets in; that is the
   accepted single point.
2. `RunSSH: true` in `tailscale debug prefs`. Set by the module. **Never run a bare
   `tailscale up --ssh`** to fix it: `up` resets every flag not respecified. `sudo tailscale
   set --ssh` is the runtime form.
3. An `ssh` rule in the tailnet ACL (admin console). Personal tailnets ship a default one.
   The pass condition is a real login from the Mac, not the setting.

What it grants: whatever the ACL says, which on a personal tailnet's default rule is a
shell as any user, root included, with no key and no password. The controls on that are
tailnet lock (no unsigned node can join and use it, section 3) and the Mac's own security.
Nothing on this box, not opensnitch, auditd, or the sandboxes, gates an incoming session.
The security register carries this as E5.

**Mosh** was meant to ride on top: `mosh nixos` runs `mosh-server` through the SSH login and
then hands the session to UDP 60000-61000, which `programs.mosh` opens on every interface.
Over Tailscale SSH this was unverified here (section 7).

_Amended 2026-09-04: off by decision. `my.network.mosh.enable = false` in `hosts/nixos-scepter.nix`:
mosh bootstraps through an OpenSSH login, no sshd runs here, and Tailscale SSH is not that
login, so the module was dead weight. `programs.mosh` is not enabled and UDP 60000-61000 is
closed. Flip it together with sshd if a roaming shell is ever wanted._

---

## 3. Tailnet lock

**Enabled.** Read live 2026-09-03: `tailscale lock status` prints "Tailnet Lock is
ENABLED" and "This node is accessible under Tailnet Lock", signature kind direct. Two
statements elsewhere said otherwise and were corrected the same day: the module header
called the lock "deferred", and the root-reinstall record said "until it is on". The lock
has been on since at least 2026-08-19 (`subsystems/portability/2026-08-19_machine-rebuild.md`
already plans around it).

What it does: the control plane can no longer admit a node on its own. A new node key must
be signed by one of the trusted signing keys, so a compromised Tailscale account cannot add
a device and walk in through Tailscale SSH. What it does not do: revoke a node that is
already signed. A stolen machine is removed in the admin console, and deletion is what
revokes it.

**Trusted signing keys**, confirmed 2026-09-03 (root-reinstall step 12) and re-read
2026-09-04 with `tailscale lock status`, which the `--operator` flag lets the desktop user
run without sudo:

| holder | key |
|---|---|
| MacBook, current | `tlpub:2f1be775771a67ba8bccb5ba2ea30d365ff2c67f773a41ee7f47046c24d913c5` (added 2026-09-15) |
| this box, post-reinstall | `tlpub:df40b8db16eb2a613dca6466e03a06f3b4b8e76099796ae41315d35effdb2942` |
| MacBook, pre-reinstall, dead | `tlpub:a186ab17fd929736385edadeb59a48cca83b71af2c5cfba017b4fa27c0072d48` (removed 2026-09-15; never re-trust) |
| this box, pre-wipe, dead | `tlpub:4a73e299a7547f8f8b79579dbb2d3d82b04fcc521389db2b19587da8340a27c0` (removed; never re-trust) |

Both dead keys are gone: the trusted set today is exactly the first two rows.

**Amended 2026-09-15, and this is the trap worth carrying forward: a reinstall silently
drops signer status, and the admin console keeps advertising it on the node that no longer
exists.** `174-macbook-pro-2024` still carried a "Signing node" badge in the console weeks
after the Mac behind it had been reinstalled. The rebuilt machine came back as a new node
with a new lock key (`2f1be775`) that had never been trusted, so the console showed two
signers while only one (this box) could actually sign. **Never read "the Mac's key" off a
note or a console badge. Read `This node's tailnet-lock key:` from `tailscale lock status`
ON the machine and check it against the trusted list on another.**

**Deleting a node does not remove its signing key**, which is the other half of the same
trap: the two are separate objects and the console's delete touches only the first.

**The add-before-remove rule below was broken on 2026-09-15**, in the direction it warns
about: the old key was removed while the new Mac was not yet trusted, leaving exactly one
signer, and that one the parked archive box. Caught by reading `tailscale lock status`
afterwards rather than by any error: the removal succeeds quietly. Two things made it
recoverable, and neither should be relied on again: this box was online and still trusted,
and removing the key that had signed it did **not** lock it out, because its node signature
carried a `WrappingPubkey` of its own key, so it re-signed itself and its `KeyID` simply
became `self`.

**`tailscale lock log` is the truth, not `lock status`.** An `add-key` / `remove-key` entry
is what actually landed. `lock status` lags it by seconds, so a key missing from the list
straight after a change is not evidence the change failed: check the log before retrying.

**The reinstall dance**, which every root wipe repeats because the signing key lives in
`tailscaled.state` on the root SSD:

```sh
# on the new install
sudo tailscale up                     # prints the auth URL; the node lands "locked out"
sudo tailscale lock status            # shows this node's new tlpub: key
# on the Mac (the surviving signing node)
tailscale lock sign nodekey:<hex>     # admit the new node
tailscale lock add tlpub:<new>        # trust its signing key, BEFORE removing the old
tailscale lock remove tlpub:<old>
tailscale lock status
```

Add before remove, so the trusted set never drops to one key. If both signing nodes are
ever lost together the only way back is the disablement secret, whose existence in Bitwarden
has never been confirmed (section 7).

---

## 4. Identity, expiry, and what a reinstall changes

- **Node key expiry.** This node's key expires 2027-03-03, the Mac's 2027-02-13. The pairing
  runbook's step 1 says to turn expiry off for this node in the admin console because an
  expired key is a remote desktop that stops working with no local symptom. That was done
  for the pre-wipe node and has **not** been done for the new one (section 7).
  _Amended 2026-09-04: done for this node; `tailscale status --json` reads
  `Self.KeyExpiry: null`. The Mac's key still expires 2027-02-13._
- **`tailscaled.state` is deliberately not backed up.** `services/restic.nix` excludes it: a
  replacement machine mints a fresh node key and the surviving signing node admits it.
  Restoring the old state would resurrect the very node the theft procedure deletes.
- **So every reinstall is a new node**: new node key, new `100.x` address, new lock key,
  and the old admin-console entry must be deleted first or the new one registers as
  `nixos-1`. The `nixos-live*` nodes a rescue stick creates (root-reinstall Part 3) are
  deleted the same way afterward.
- **Consequence of the new address.** Anything that stored `100.64.0.1` is now pointing
  at nothing: the Mac's saved Moonlight host, and the default in
  `subsystems/remote-desktop/2026-08-25_mac-mic-send.sh`, which was changed to the MagicDNS
  name on 2026-09-03 so it does not break again. Moonlight is re-paired per the pairing
  runbook.
- **Taildrop** (`tailscale file cp <file> <node>:` and `tailscale file get <dir>`) is the
  in-band way to move a small file between nodes, and is how the rescue stick received the
  Mac's SSH public key on reinstall day.

---

## 5. What rides on the tailnet

Each of these is owned elsewhere; this is the map, not a second copy.

| use | client | state | record |
|---|---|---|---|
| Remote desktop (Sunshine, Moonlight) | Mac | live, 120 Hz | `subsystems/remote-desktop/2026-08-17_sunshine-design.md`, pairing runbook |
| Remote mic (RTP into PipeWire) | Mac | host half built; Mac sender deferred | `subsystems/remote-desktop/2026-08-25_client-microphone.md`, the client-rebuild notes |
| Remote shell (Tailscale SSH) | Mac | verified 2026-09-03; mosh off by decision since 2026-09-04 | section 2 |
| Taildrop (files sent to this node) | Mac, phone | live 2026-09-15; lands in `~/inbox` by itself | `network/taildrop.nix`, and below |
| Immich from the phone | phone | designed; the phone is not a node | `services/immich.nix` |
| Syncthing with the phone | phone | designed; pairing is app state, path unverified over the tailnet | `network/syncthing.nix` |
| Remote builder for the Mac | Mac | planned | `subsystems/portability/2026-09-02_macos-parity.md` |
| rsync ingest from the Mac | Mac | one-off, done | `subsystems/security/plans/2026-08-11_ingest-security-plan.md` |
| Rescue stick driven from the Mac | live USB | used 2026-09-03 | `subsystems/portability/2026-09-03_root-reinstall.md`, Part 3 |
| Guests (libvirt, podman) | none | out of scope by decision: a guest window rides the Sunshine session | `subsystems/virtualization/2026-08-22_plan.md` |

On guests: libvirt's `default` NAT and podman's network are separate from `tailscale0` and
nothing here routes them onto the tailnet. Whether a NAT'd guest can reach a `100.x` address
through the host's routing has not been tried and is not needed.

**Taildrop, added 2026-09-15, because it does not work the way the other platforms do.**
Sending a file to this node does not put it anywhere. The daemon parks it in an inbox under
`/var/lib/tailscale` and waits; `tailscale file get <dir>` is a manual pull, and it MOVES
the file rather than copying it, so until someone runs that command the file exists and is
invisible. This was hit in practice on 2026-09-15: a screenshot sent from the Mac appeared
to vanish.

`network/taildrop.nix` closes it with a Home Manager user unit running
`tailscale file get --loop`, so arrivals are collected as they come. Three things about it
are deliberate:

- **It writes to the XDG download directory, read from the option rather than hardcoded**,
  which on this machine is `~/inbox` and not `~/Downloads` (`desktop/user-dirs.nix`). If
  that decision changes, Taildrop follows it.
- **`--conflict=rename`.** The default, `skip`, leaves a same-named file in the daemon's
  inbox and logs an error, which is the same invisible failure this unit exists to remove.
- **It needs no sudo only because of `--operator=simmeringc`** in `network/tailscale.nix`.
  Remove that flag and this unit fails on permissions rather than quietly receiving
  nothing.

Sending *from* here is `tailscale file cp <file> <node>:` and needs no service.

---

## 6. Tailcat

Tailscale open-sourced tailcat on 2026-08-28: "like netcat, but over Tailscale's data
plane, without Tailscale's control plane". BSD-3-Clause, `github.com/tailscale/tailcat`,
also a Go package. It is Tailscale's WireGuard, NAT traversal and DERP relays with no
account, no login, no tailnet, no ACL, no MagicDNS and no IP address the operating system
ever sees.

**How a connection forms.** The server generates a WireGuard keypair (ephemeral, or a
saved named key) and picks a DERP region. It prints a tailcat address: `tc` followed by
base64 CBOR of its public key, its path-discovery key and the DERP bootstrap info. That
string goes to the client by some other channel (or a DNS TXT record `tailcat=tc...`). The
client connects to that DERP, sends a rendezvous message to the server's public key, and on
acceptance the two negotiate a direct path with DERP as fallback. Everything above WireGuard
is a userspace TCP stack inside the process: no TUN device, no route, no interface, nothing
for opensnitch to attribute beyond the process's own UDP to a DERP host.

**What that means next to the tailnet.**

| | tailnet | tailcat |
|---|---|---|
| who can connect | signed nodes, per ACL | anyone holding the address |
| identity | account + node key + lock | the address is the credential |
| address | stable `100.x`, MagicDNS name | none; one server, one address, per key |
| peers | mesh | one server, its clients |
| services reachable | everything on the trusted interface | only what `serve` names |
| lifetime | persistent | the session, unless a saved key |
| OS involvement | `tailscale0`, firewall, resolver | none |
| relay | Tailscale DERP, unmetered for the tailnet | Tailscale DERP, throttled, metadata-logged, "not intended for privacy or high-throughput" |
| stability | supported product | "no API or CLI stability promises" |

**Decision, 2026-09-03: tailcat is not for anything between this box and the Mac.** Every
use in section 5 depends on what tailcat drops: a fixed address, a name, an ACL, the lock.
The tailnet is already the right tool there, and adding a second data path with weaker
controls would be a step down.

**Where it does fit here, and the one case that already happened:** a machine that should
never be enrolled. The rescue stick in the root reinstall was enrolled as `nixos-live`, then
`nixos-live2`, each a node to sign under lock and delete afterward, and the SSH key had to be
moved by Taildrop. With tailcat the stick runs `tailcat serve no-auth-ssh`, the address is
read off the monitor into the Mac, and `tailcat ssh <address>` is a root shell with nothing
to sign and nothing to delete. The same shape applies to a friend's box, a cloud VM for an
afternoon, a CI runner. The rule: **if the machine will exist next week, enrol it; if not,
tailcat.**

**The commands**, from upstream's README as of 2026-09-03:

```sh
tailcat                                  # server: stdin/stdout pipe, prints its tc... address
echo hello | tailcat <address>           # client side of the pipe
tailcat serve 8080,8443                  # expose local ports
tailcat forward <address> 18080:8080     # map a served port to a local one
tailcat serve no-auth-ssh                # a shell for anyone with the address
tailcat ssh <address> [cmd]
tailcat recv ~/inbox ; tailcat cp report.pdf <address>:
tailcat serve files ; tailcat ls -l <address>
tailcat socks <address> curl http://server.tailcat:8081/
tailcat ping --until-direct <address>    # watch it leave the relay
tailcat genkey --key=default --region=den   # a saved key: same address every time
tailcat genkey --list ; tailcat genkey --delete --key=default
tailcat parse <address>                  # what a tc... string contains
```

**Installing it on this machine: not possible today, verified.** It is not in the nixpkgs
this flake pins (`nix eval nixpkgs#tailcat` has no such attribute). Its own flake fails:

```
go: go.mod requires go >= 1.27.1 (running go 1.27.0; GOTOOLCHAIN=local)
```

Upstream's pinned nixpkgs ships Go 1.27.0, and overriding with this repo's nixpkgs
(`--inputs-from ~/nixos --override-input nixpkgs nixpkgs`) fails the same way on 1.27rc2;
this repo's Go is 1.26.5. Until a nixpkgs with Go 1.27.1 lands, the working paths are the
container image `ghcr.io/tailscale/tailcat:latest` under podman (`virtualization/podman.nix`
is enabled; untested) or a static release binary, which needs no `nix-ld`. When it is
wanted, `nix run github:tailscale/tailcat` is the right form: run, not installed, matching
the one-off shape of the tool. Nothing in the repo declares it, and nothing should until a
use is real.

**Security notes, for whoever runs it here.**

- The address is a bearer credential. Treat `tc...` like a password: never paste it into a
  chat or a commit, and never `serve no-auth-ssh` on this box, only on a throwaway.
- Tailnet lock and the ACL do not apply. A tailcat server on this machine is a door the
  whole security posture does not know about, which is the reason for the decision above.
- A saved key (`genkey`) is a persistent address that may have been shared before; the CLI
  says at start which kind it is using. Ephemeral is the default and the safer one.
- The relay logs metadata. Direct paths are the norm on a LAN; off it, assume the relay.

---

## 7. Open, unverified, owed

- [x] **Disable key expiry for the post-reinstall node** in the admin console
      (root-reinstall step 12, which now carries the check). Done: `Self.KeyExpiry: null`
      read 2026-09-04. The 2027-02-13 expiry noted here was the OLD Mac node's and died
      with it; the current Mac's expiry has not been read.
- [x] **`sudo tailscale lock status`**: trusted set confirmed 2026-09-03, and again
      2026-09-15 after the Mac's node was replaced; this box's key and the current Mac's
      `tlpub:2f1be775...`, both dead keys removed.
- [ ] **Tailnet-lock disablement secret** in Bitwarden. Open since 2026-08-19. The operator
      reported checking it on 2026-09-15 before the lock was changed, in passing rather
      than as a deliberate verification, and it cannot be verified from this box at all.
      Left open on purpose: this is the one secret that recovers a total loss of signing
      keys, and "someone said yes once" is not the standard it deserves. Close it by
      looking at the Bitwarden item and writing down which item holds it.
- [ ] **Delete the `nixos-live*` nodes and the old `nixos` entry** in the admin console, if
      not already done (root-reinstall throwaways).
- [x] **Mosh over Tailscale SSH**: closed 2026-09-04 without the test. mosh needs the
      OpenSSH login it bootstraps through and no sshd runs here, so the module was dead
      weight; `my.network.mosh.enable = false` in `hosts/nixos-scepter.nix` by decision (section 2).
- [ ] **The Mac's mic sender and Moonlight host** point at the new address (section 4).
- [ ] **The phone** on the tailnet, if Immich or Syncthing over it are ever wanted for real;
      until then both modules describe a path nothing exercises.
- [ ] **Tailcat, revisit** when nixpkgs carries Go 1.27.1 or a `tailcat` package. Check
      with `nix eval nixpkgs#tailcat.version` after a Security Manager update lands.
