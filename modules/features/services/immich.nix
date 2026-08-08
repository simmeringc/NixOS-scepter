# Immich self-hosted photo server (the FOSS Google Photos replacement): web UI, iPhone
# auto-backup, face recognition, and semantic search. Runs through the native NixOS
# module, no containers: nixpkgs wires the API server, the machine-learning sidecar,
# Postgres (with the vector extension), and Redis as ordinary systemd services, and
# nixpkgs maintainers carry the upgrade migrations. Enabled per host with
# my.services.immich.enable.
#
# Reachability is deliberate: the server binds all interfaces, but the LAN firewall
# stays closed. The phone reaches it over Tailscale (tailscale0 is a trusted
# interface, see network/tailscale.nix), and this machine uses http://localhost:2283.
# Flip openFirewall below only if plain-LAN devices ever need direct access.
#
# First-run steps after the rebuild:
#   1. Open http://localhost:2283 and create the admin account.
#   2. Install the Immich app on the phone, point it at http://<tailscale-name>:2283,
#      log in, and select the albums to back up.
{
  flake.modules.nixos.immich =
    { config, lib, ... }:
    let
      cfg = config.my.services.immich;
    in
    {
      options.my.services.immich.enable =
        lib.mkEnableOption "Immich self-hosted photo server (web UI, phone backup, ML search)";

      config = lib.mkIf cfg.enable {
        # The nixpkgs module's tmpfiles rule for a custom mediaLocation is type 'e': it
        # fixes ownership and mode on an existing directory but never creates it, and the
        # server crash-loops on the missing path (EACCES under /srv). This 'd' rule does
        # the creation; the module's own rule keeps enforcing immich:immich 0700.
        systemd.tmpfiles.rules = [ "d /srv/immich 0700 immich immich -" ];

        services.immich = {
          enable = true;

          # The originals are the archive: keep them at one clear top-level path so
          # backup tooling targets a single directory. The module creates and owns it
          # (tmpfiles). It lives on the root NVMe for now; move it to a dedicated data
          # mount if the library outgrows the disk.
          mediaLocation = "/srv/immich";

          # Bind beyond localhost so tailnet peers (the phone) reach the server. The
          # firewall still blocks the LAN: only tailscale0 is trusted.
          host = "0.0.0.0";
          port = 2283;
          openFirewall = false;

          # Declarative system settings. Trade-off, accepted deliberately: when a
          # config file is set, the admin "system settings" pages in the web UI become
          # read-only. Set this attribute to null to hand control back to the UI.
          settings = {
            # Store uploads as date-foldered originals (YYYY/YYYY-MM-DD/name.ext),
            # not UUID blobs: the directory tree stays a readable archive that
            # outlives Immich itself.
            storageTemplate = {
              enabled = true;
              template = "{{y}}/{{y}}-{{MM}}-{{dd}}/{{filename}}";
            };
            # Nightly Postgres dump into <mediaLocation>/backups. A NixOS generation
            # rollback does not undo an Immich database migration; these dumps are the
            # recovery path, so back up this directory together with the originals.
            backup.database = {
              enabled = true;
              cronExpression = "0 02 * * *";
              keepLastAmount = 14;
            };
          };

          # Machine learning (faces, semantic search) runs on the CPU by default,
          # which is fine for a personal library: indexing is a one-time cost per
          # photo. CUDA offload to the GPU is a possible follow-up if imports feel
          # slow (swap in the CUDA variant of immich-machine-learning).
        };
      };
    };
}
