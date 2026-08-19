# Supply-chain hygiene (endpoint security plan Part 1, Layer 5 / Phase 2).
# Aimed at the documented threat: malicious packages you asked a package manager to run.
# Cross-layer (a NixOS module and a Home Manager module in one file):
#
#   nixos: pin the binary-cache trust anchor. Trusting a cache key means accepting any
#     code it signs into the system closure, forever, so the anchor is kept minimal and
#     authoritative (mkForce, so nothing, not a module and not a flake, can widen it
#     unreviewed). accept-flake-config = false stops a third-party flake from silently
#     injecting its own substituter/key. Per-project caches, if ever wanted, go in a
#     deliberate edit here, never via a flake prompt.
#
#   homeManager: refuse npm/pnpm lifecycle scripts by default. install-time postinstall
#     scripts are the npm attack vector (Shai-Hulud, chalk/debug). Both tools honor
#     ignore-scripts in ~/.npmrc.
#
# gitleaks (the third Phase 2 item) already landed separately as the repo's pre-commit
# gate (dev/git.nix + .githooks/). Substituter audit of ~/.local/share/nix/
# trusted-settings.json is a one-time manual check, noted in the plan, not a module.
{
  flake.modules.nixos.supply-chain =
    { config, lib, ... }:
    let
      cfg = config.my.security.supplyChain;
    in
    {
      options.my.security.supplyChain.enable =
        lib.mkEnableOption "supply-chain hygiene (minimal cache trust anchor + npm/pnpm script refusal)";

      config = lib.mkIf cfg.enable {
        nix.settings = {
          # The ONLY trusted binary cache. mkForce makes this the authoritative anchor:
          # a future input that needs another cache is a deliberate, reviewed edit right
          # here, not an accident. A missing cache just builds from source (safe, slower).
          substituters = lib.mkForce [ "https://cache.nixos.org/" ];
          trusted-public-keys = lib.mkForce [
            "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
          ];

          # Do not let a flake's own nixConfig add substituters/keys without a reviewed
          # edit. Closes the "trust this flake's cache?" injection path.
          accept-flake-config = false;
        };
      };
    };

  flake.modules.homeManager.supply-chain =
    {
      osConfig,
      lib,
      ...
    }:
    let
      # No `or` on my.roles: the standalone stub always carries it.
      enabled = (osConfig.my.security.supplyChain.enable or false) && osConfig.my.roles.cli;
    in
    {
      config = lib.mkIf enabled {
        # ignore-scripts refuses lifecycle scripts (preinstall/postinstall/etc.) for both
        # npm and pnpm. Trade-off, on the record: packages with native addons that compile
        # in a postinstall (esbuild, better-sqlite3, ...) will need an explicit
        # `npm rebuild <pkg>` / pnpm allowlist. Hygiene over convenience, per the plan.
        # This is a read-only symlink, so `npm config set` won't write here; change the
        # policy in this module.
        home.file.".npmrc".text = ''
          ignore-scripts=true
        '';
      };
    };
}
