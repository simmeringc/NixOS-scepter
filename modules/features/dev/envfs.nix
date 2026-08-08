# envfs: resolve hard-coded FHS binary paths (/bin/*, /usr/bin/*) from PATH.
# The companion to nix-ld.nix: nix-ld makes foreign *binaries* loadable, envfs
# makes foreign *paths* resolvable. It mounts /bin and /usr/bin as a small FUSE
# fs that looks the requested name up in the calling process's PATH, so
# /bin/bash, /bin/zsh, and #!/usr/bin/python shebangs work without maintaining
# per-tool symlinks. The trigger was Buzz's agent installer (apps/buzz.nix),
# whose Unix code spawns /bin/zsh-else-/bin/bash unconditionally; the class is
# much wider (vendor install scripts, IDE helpers, anything written for FHS).
#
# Deliberate trade-off: like nix-ld this relaxes FHS emptiness on purpose. What
# a path resolves to now depends on the caller's PATH, which is exactly the
# dynamic behavior that makes it maintenance-free. /bin/sh and /usr/bin/env
# keep working (envfs serves them, and the real files remain underneath the
# mount if envfs ever stops).
#
# Gated on the cli role, same reasoning as nix-ld.nix.
{
  flake.modules.nixos.envfs =
    { config, lib, ... }:
    {
      config = lib.mkIf config.my.roles.cli {
        services.envfs.enable = true;
      };
    };
}
