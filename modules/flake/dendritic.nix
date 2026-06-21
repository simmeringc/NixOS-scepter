# Dendritic module storage.
#
# Declares `flake.modules.<class>.<name>` as a two-level tree of deferredModules:
#   class = nixos | homeManager | darwin | ...
#   name  = an aspect/feature ("base", "desktop", ...)
#
# Because the leaves are `deferredModule`, any number of files may contribute to the
# same name and their definitions merge into one module. That is what lets a feature
# be assembled from many small files (for example, all of base/* into modules.nixos.base).
#
# Hosts consume these via `builtins.attrValues config.flake.modules.<class>`.
{ lib, flake-parts-lib, ... }:
{
  options.flake = flake-parts-lib.mkSubmoduleOptions {
    modules = lib.mkOption {
      type = with lib.types; lazyAttrsOf (lazyAttrsOf deferredModule);
      default = { };
      description = ''
        Dendritic module storage, keyed by class then by name. Values are
        deferredModules and merge across files that share a name.
      '';
    };
  };
}
