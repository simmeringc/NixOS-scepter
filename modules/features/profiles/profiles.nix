# Host profiles (the host-facing knob). A host picks one profile; the profile sets the
# derived "roles" that individual features gate on. So instead of flipping ~15 feature
# toggles per machine, a host enables a single profile.
#
#   workstation = graphical daily driver: desktop + GUI apps + full dev toolchain.
#   server      = headless box: CLI dev toolchain + networking, no desktop or GUI apps.
#
# Mechanism: a profile sets two roles, my.roles.graphical and my.roles.cli. Each feature
# gates its config on a role rather than on a profile name, so the feature stays decoupled
# from the profile set:
#   - NixOS-class features read  config.my.roles.*  (same system config).
#   - Home Manager features read osConfig.my.roles.*  (HM runs as a NixOS module, so each
#     HM module sees the system config as osConfig).
#
# A host can still go off-profile: set my.roles.* directly for a custom mix, or override a
# single feature. To add a finer per-feature toggle later, give that feature a
# my.<area>.<name>.enable option defaulting from its role and gate on it instead of the
# role directly (the host-service features like tailscale/nvidia already use that pattern).
{
  flake.modules.nixos.profiles =
    { config, lib, ... }:
    let
      ws = config.my.profiles.workstation.enable;
      srv = config.my.profiles.server.enable;
    in
    {
      options.my.profiles = {
        workstation.enable = lib.mkEnableOption "graphical workstation profile (desktop, GUI apps, full dev toolchain)";
        server.enable = lib.mkEnableOption "headless server profile (CLI dev toolchain + networking, no GUI)";
      };

      # Derived roles that features gate on. Set from the profile, not by hosts (a host may
      # still override them for a non-standard mix; they are plain options, not read-only).
      options.my.roles = {
        graphical = lib.mkOption {
          type = lib.types.bool;
          default = ws;
          description = "Host runs a graphical desktop and GUI apps (set by the workstation profile).";
        };
        cli = lib.mkOption {
          type = lib.types.bool;
          default = ws || srv;
          description = "Host wants the interactive CLI toolchain (set by either profile).";
        };
      };

      # A workstation defaults to the GNOME desktop; a headless host to no desktop. Both are
      # mkDefault, so a host overrides freely (for example my.desktop.environment = "plasma").
      config.my.desktop.environment = lib.mkDefault (if ws then "gnome" else "headless");
    };
}
