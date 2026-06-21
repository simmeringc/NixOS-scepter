# Container tier (Podman). Enable per host with my.virtualization.podman.enable. This is
# the "apartment" tier: containers share the host kernel (namespaces/cgroups, not a
# separate kernel), so they are Linux-only and lighter-isolation than a VM but start in
# under a second. The right tool for running pre-packaged Linux software and app services
# you trust; for full isolation or non-Linux guests use the libvirt feature
# (virtualization/libvirt.nix).
#
# Podman over Docker on purpose: fully FOSS (no proprietary Desktop, no root daemon),
# rootless by default, and a drop-in for Docker images, Dockerfiles, and registries.
{
  flake.modules.nixos.podman =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.virtualization.podman;
    in
    {
      options.my.virtualization.podman.enable =
        lib.mkEnableOption "Podman containers (rootless, Docker-compatible)";

      config = lib.mkIf cfg.enable {
        virtualisation.podman = {
          enable = true;
          # Put a `docker` command on PATH aliased to podman, and expose a Docker-API
          # socket, so Docker images and tools that speak to the Docker socket work
          # unchanged. Safe here because the Docker daemon itself is not enabled.
          dockerCompat = true;
          dockerSocket.enable = true;
          # Let containers resolve each other by name on the default network, which
          # multi-container (compose-style) stacks rely on.
          defaultNetwork.settings.dns_enabled = true;
        };

        # The compose workflow on Podman (multi-container stacks from a compose file).
        environment.systemPackages = [ pkgs.podman-compose ];
      };
    };
}
