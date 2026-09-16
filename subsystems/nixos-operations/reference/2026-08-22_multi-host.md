# 2026-08-22_multi-host.md: two machines from one flake

_Snapshot: 2026-08-22. Status: **REFERENCE, mechanics only — no second host exists
yet.** Written when a Strix Halo mini PC entered consideration as a second machine. The
scenario-specific half (what migrates, what stays dormant, what to audit) is
[`../../portability/2026-08-22_hardware-migration.md`](../../portability/2026-08-22_hardware-migration.md);
this file is the how, and it stays true independent of any purchase._

## The repo already supports this

The dendritic layout was built so hosts are thin and features are shared. Adding a
machine adds no architecture, only two files:

1. **`modules/hosts/<name>.nix`** — the new host: pick a profile, point at its
   hardware scan, flip host facts, and enable the `my.*` options this machine wants.
   `modules/hosts/nixos-scepter.nix` is the template to copy from.
2. **`hardware/<name>.nix`** — its scan half generated on the new machine by the bootstrap
   script (the README's everyday-commands section). Since 2026-09-03 `hardware/nixos-scepter.nix`
   also carries an authored half, the root disk's disko layout, so a host that wants an
   encrypted root writes that half by hand, and the file is never deleted to regenerate
   the scan.

Both machines then build from one repo:

```bash
nixos-rebuild switch --flake .#nixos      # this tower
nixos-rebuild switch --flake .#<name>     # the other machine
```

Every feature module stays in the tree regardless of who enables it. A module no host
enables is dormant, not deleted: it evaluates to nothing, costs nothing at build time,
and keeps its git history and its subsystem records. That is the mechanism that lets
hardware-specific work (the NVIDIA stack, for example) survive a hardware change
intact.

## Where per-host divergence goes

In order of preference:

- **`my.*` option values in the host file.** This is the designed path. Anything
  already an option diverges for free: `my.desktop.niri.parkingOutput`, the
  device-manager roles/expectedModes/parking attrsets, feature toggles like
  `my.network.sunshine.enable`.
- **A new option on an existing feature.** When a feature hardcodes something the
  second machine needs different, the fix is promoting the hardcode to a `my.*`
  option with the current value as default — not copying the module.
- **App-managed state diverges by itself.** Anything living in `~/.config` outside
  the repo (sunshine.conf, Noctalia settings) is per-machine by nature and needs no
  repo mechanism.

The remaining gap is **shared authored files**: dotfiles the repo links as one
out-of-store file for every host, edited by hand. `desktop/niri/config.kdl` is the
big one — it names this tower's connectors, EDID identities, and render device
inline. A second host needs either a per-host variant of such files or a
host-conditional link; which, is a decision for when the machine is real. The
hardware-migration record carries the audit list of what leaked into shared files.
