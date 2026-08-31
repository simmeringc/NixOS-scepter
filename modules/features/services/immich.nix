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
# The services start at boot (WantedBy=multi-user.target), not at login, so the library is
# up before anyone logs in and the phone can back up to a machine sitting at the greeter.
# The launcher entry at the bottom of this file is only a window onto that.
#
# First-run steps after the rebuild:
#   1. Launch "Immich" from the app menu (or open http://localhost:2283) and create the
#      admin account.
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

  # Launcher entry: the web UI as a Brave app window, no tabs and no address bar, sitting
  # in the menu next to real applications. Same mechanism as comms/fastmail.nix.
  #
  # A browser window rather than a native client because there is no native client: nixpkgs
  # carries the server, immich-go, and the kiosk/frame projects, and nothing else. Upstream
  # ships a phone app and a web app, so the web app IS the desktop app.
  #
  # Gated on the service AND the graphical role. The service gate needs `or false` because
  # the standalone Home Manager entrypoint (hosts/home.nix) injects a stub osConfig holding
  # only my.roles, and a bare attribute path would throw there. Resolving to false is also
  # the right answer: a machine without the server has nothing on localhost:2283.
  flake.modules.homeManager.immich =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      # Immich ships no icon of its own outside its web assets, and no installed theme has
      # one, so bake the logo into hicolor under the name the entry asks for.
      #
      # This replaced an absolute /nix/store path in Icon=. Note what that change is and is
      # not: BOTH forms load: Quickshell's icon provider was measured resolving the store path
      # and the bare name alike, warning only on a genuinely unknown name, so the absolute
      # path was NOT the cause of any missing icon and swapping it fixed nothing by itself.
      # What the named form buys is that the entry stops carrying one immich build's store
      # path, which otherwise dangles the moment that path is collected while the entry lives
      # on. It is also what every packaged app here does (Sunshine ships
      # Icon=dev.lizardbyte.app.Sunshine the same way).
      #
      # Delivered through home.packages rather than xdg.dataFile so it lands in the user
      # profile beside the desktop entry itself, in one of the XDG_DATA_DIRS the lookup
      # already walks. Every directory used here is one hicolor's index.theme actually lists,
      # since a size it does not declare is a size the lookup skips.
      #
      # The sources are the stock favicons (favicon.png is a full-bleed 512px logo). Do NOT
      # reach for the manifest-icon-* files beside them: those are maskable, so they carry
      # safe-zone padding and would render visibly inset. Reaching into the server package's
      # build output does couple this to upstream's layout, but a move there fails the build
      # loudly, and a wrong path is then a local one-line fix -- unlike the vendor-CDN rot
      # that ruled out an Electron client in comms/fastmail.nix.
      immichIcon = pkgs.runCommand "immich-icon" { } ''
        src=${pkgs.immich}/lib/node_modules/immich/build/www
        install -Dm444 "$src/favicon.png" "$out/share/icons/hicolor/512x512/apps/immich.png"
        install -Dm444 "$src/favicon-96.png" "$out/share/icons/hicolor/96x96/apps/immich.png"
        install -Dm444 "$src/favicon-48.png" "$out/share/icons/hicolor/48x48/apps/immich.png"
        install -Dm444 "$src/favicon-32.png" "$out/share/icons/hicolor/32x32/apps/immich.png"
        install -Dm444 "$src/favicon-16.png" "$out/share/icons/hicolor/16x16/apps/immich.png"
      '';
    in
    {
      config = lib.mkIf (osConfig.my.roles.graphical && (osConfig.my.services.immich.enable or false)) {
        home.packages = [ immichIcon ];

        xdg.desktopEntries.immich = {
          name = "Immich";
          comment = "Self-hosted photo library";
          # localhost, not the tailscale name: this machine reaches its own server directly,
          # so the entry keeps working with the tailnet down. The phone is the side that
          # needs Tailscale.
          exec = "brave --app=http://localhost:2283";

          # A bare theme name, resolved against the hicolor tree immichIcon installs above.
          icon = "immich";

          # Network, not Graphics, and the difference is not cosmetic. Noctalia's launcher
          # groups an entry by the first hit in its own priority list (AudioVideo, Chat,
          # WebBrowser, Game, Development, Graphics, Office, Education, System, Network,
          # Misc), and Graphics outranks Network there, so leaving Graphics in would pin the
          # icon to the image-editor group whatever else is listed beside it. Network files
          # it with Sunshine (RemoteAccess;Network), which is the right neighbourhood: both
          # are self-hosted servers on this box reached over HTTP, not local applications.
          #
          # Photography is dropped rather than kept alongside. The XDG spec ties it to the
          # Graphics and Office main categories, so Network;Photography is a pairing the
          # build-time validator has grounds to reject (see the Exec-quoting note in
          # input/web-configurators.nix for how unforgiving that validator is), and the
          # Comment above already says what this is.
          categories = [ "Network" ];

          # Ties the window back to this entry, so the bar shows this icon and name instead
          # of treating it as an unrecognised Brave window.
          #
          # MEASURED on the live window (2026-08-31), not derived: Chromium names an --app
          # window's Wayland app_id <browser>-<host>_<path>-<profile>, with '/' becoming
          # '_'. The --class flag does NOT set this on Wayland, whatever it looks like it
          # should do; see the longer account in fastmail.nix.
          #
          # THE PORT IS NOT IN THE STRING (Chromium takes the host alone), so this matches
          # any `brave --app=http://localhost:<anything>` window. Immich is the only such
          # entry today. A second one would collide here and need a separate browser
          # profile to stay distinguishable.
          settings.StartupWMClass = "brave-localhost__-Default";
        };
      };
    };
}
