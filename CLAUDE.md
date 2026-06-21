# Project: nixos configuration

Read `nixos_readme.md` first. It is the source of truth for the architecture and
conventions. These are the short rules; the readme has the detail and the section
references.

## Structure

- This is a dendritic flake-parts config. Store modules under
  `flake.modules.<class>.<name>` (see nixos_readme.md §5.1a), never the bare
  `flake.nixosModules.*` / `flake.homeModules.*` outputs.
- Custom options live under the `my.*` namespace.
- Add capability by writing or extending a feature module that declares a `my.*`
  option, then enable it in the host (`modules/hosts/nixos.nix`). Merge into an
  existing aspect name, or add a new one. Do not inline into a shared base.
- `flake.nix` and `default.nix` are entry points, not modules. Never name a real
  module `default.nix`.

## Editing

- Comment every file and every non-obvious line (nixos_readme.md §6.1). Explain the
  why, not the what.
- Do not use em dashes in code, comments, or docs.
- Do not edit `hardware-configuration.nix` by hand or bump `system.stateVersion`.
- Format and lint before declaring done: `nix fmt`, `statix check`, `deadnix`,
  `nix flake check`. The `unknown flake output 'modules'` warning is expected.
- Verify with `nix flake check` and a `nixos-rebuild build` before claiming success.

## ~/.claude handling

Only the authored layer of `~/.claude` is declarative: the `claude-code` package and
the global `CLAUDE.md`, wired in `modules/features/home/claude-code.nix`. The live
`settings.json`, session state, history, caches, and credentials stay app-managed or
out of Nix on purpose.
