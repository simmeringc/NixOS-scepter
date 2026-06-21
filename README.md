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
- Hosts pick a profile (`my.profiles.workstation` / `my.profiles.server`), which sets
  roles (`my.roles.graphical` / `my.roles.cli`) that features gate on. NixOS features
  read `config.my.roles.*`; Home Manager features read `osConfig.my.roles.*`. Build a
  host through `flake.lib.mkHost` (`modules/hosts/mkHost.nix`); copy
  `modules/hosts/_template.nix.example` to add one. See nixos_readme.md §5.5.
- Per-host hardware scans live at `hardware/<hostname>.nix` (top-level, outside
  `modules/` so import-tree ignores them).

## Editing

- Comment every file and every non-obvious line (nixos_readme.md §6.1). Explain the
  why, not the what.
- Do not use em dashes in code, comments, or docs.
- Do not edit a host's `hardware/<host>.nix` scan by hand or bump `system.stateVersion`.
- Format and lint before declaring done: `nix fmt`, `statix check`, `deadnix`,
  `nix flake check`. The `unknown flake output 'modules'` warning is expected.
- Verify with `nix flake check` and a `nixos-rebuild build` before claiming success.

## ~/.claude handling

Only the authored layer of `~/.claude` is declarative: the `claude-code` package and
the global `CLAUDE.md`, wired in `modules/features/ai/claude/claude-code.nix`. The live
`settings.json`, session state, history, caches, and credentials stay app-managed or
out of Nix on purpose.
