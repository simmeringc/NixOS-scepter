# 2026-08-19_direnv-gc-roots.md: what keeps a pinned toolchain alive

_Snapshot: 2026-08-19. Status: **describes live behaviour**, unchanged since the practice
started. Moved out of `README.md` §6.5, which keeps the convention (a project we own pins its
own toolchain) and no longer carries the mechanics. Touches `services/restic.nix` for the
backup interaction and `base/nix.nix` for the weekly GC._

## The trap: `flake.lock` is not a garbage collection root

A rev-pinned `flake.nix` plus a committed `flake.lock` looks like a pin and is only half of
one. The lock **names** a store path; it does not **claim** one, and `nix-collect-garbage`
never reads it. Before the first `direnv allow`, the only thing keeping the pinned toolchain
alive is that some system generation happens to reference an identical build — which stops
being true the moment the system moves ahead.

`direnv allow` is what closes it. It builds the devshell profile and registers it as a real
GC root, so the weekly automatic collection walks past it and the project keeps working
offline and after any system bump. **Until that command runs once, the pin is inert.**

The weekly GC is generation-preserving: it frees dead store paths only and never deletes a
bootable generation. Pruning generations is always a deliberate manual act.

## Where the allow writes, and what survives a restore

Three locations, none of them hand-managed:

- **`~/.local/share/direnv/allow/<hash>`** — the trust decision, one file per `.envrc`, keyed
  by that file's absolute path. *In the backup:* **yes**, via the nightly `home` job. The
  `**/.direnv` exclude does not match this path.
- **`<project>/.direnv/`** — the built profile and the cached environment. *In the backup:*
  **no**. Excluded by `**/.direnv` in `services/restic.nix`, and gitignored.
- **`/nix/var/nix/gcroots/auto/`** — root-owned symlinks pointing back into `.direnv/`.
  *In the backup:* **no**. System state, re-registered on the next `cd`.

That split is deliberate and it is what makes restores cheap. **A restic restore onto the
same paths does not need a re-allow:** the trust record is in the backup even though
`.direnv/` is not, so the first `cd` into the project rebuilds the profile and re-registers
the root by itself.

## Consequences worth knowing

- **Trust is keyed by the absolute path of the `.envrc`.** Moving or renaming a project
  orphans both the trust record and the GC root. Re-run `direnv allow` at the new path.
- **A clone onto a fresh machine, or to a second path on this one, does need an allow.**
  The trust record does not follow the repository, only the path.
- **Changing the pinned rev moves the root onto the new build** and leaves the old version
  collectable. That is correct — we protect the toolchain in use, not every toolchain ever
  used — but it means a version bump is also the moment cheap rollback ends. If the old
  build still matters, keep it referenced before bumping.
