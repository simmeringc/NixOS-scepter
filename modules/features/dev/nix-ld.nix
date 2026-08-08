# nix-ld: run generic-Linux dynamic executables that tools download at runtime.
# NixOS ships only a stub /lib64/ld-linux-x86-64.so.2 that prints an error, so any
# app fetching prebuilt binaries breaks. The trigger here was Buzz (apps/buzz.nix):
# it downloads a managed Node.js runtime to host its Claude Code agent, and that
# Node could not exec. The same wall hits VS Code remote servers, downloaded
# language servers, and prebuilt toolchains, so this is a general fix, not a Buzz
# one. nix-ld installs a real loader at that path which resolves libraries from a
# Nix-provided set (via NIX_LD / NIX_LD_LIBRARY_PATH), keeping the system
# declarative while foreign binaries run.
#
# Deliberate trade-off: this relaxes "only Nix-built binaries run here" purity in
# exchange for compatibility; the library set stays curated and pinned by nixpkgs.
#
# nix-ld 2.x bakes in a fallback library set, so the loader works even in
# sessions started before this landed (verified live: Buzz's Node ran with no
# re-login); the NIX_LD* env vars land at next login and simply take precedence.
#
# Gated on the cli role: every interactive host benefits, headless servers too.
{
  flake.modules.nixos.nix-ld =
    { config, lib, ... }:
    {
      config = lib.mkIf config.my.roles.cli {
        # nixpkgs' default library set (stdenv.cc.cc, zlib, openssl, ...) already
        # covers Node/Electron-style binaries; extend programs.nix-ld.libraries
        # here when some tool reports a further missing lib.
        programs.nix-ld.enable = true;
      };
    };
}
