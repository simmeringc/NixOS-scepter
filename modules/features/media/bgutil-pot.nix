# PO token provider for yt-dlp: the piece that makes anonymous YouTube downloads work.
#
# YouTube now binds its stream URLs to a "proof of origin" token. yt-dlp ships the framework
# for that (extractor/youtube/pot/) but zero providers: its _builtin/ directory holds only
# cache backends, so out of the box it reports "PO Token Providers: none", falls back to
# android_vr stream URLs, and every real download dies on HTTP 403. Passing
# --cookies-from-browser also fixes the 403, but only by authenticating as the logged-in
# account, which is the opposite of what we want. This module is the anonymous route.
#
# Two halves, both from Brainicism/bgutil-ytdlp-pot-provider pinned at one tag:
#   plugin/  a few Python files yt-dlp loads, which know how to ask for a token
#   server/  a Node service that actually mints them
# The plugin needs no build, so it is copied into the store as-is and pointed at with
# --plugin-dirs. Nothing is symlinked into ~/.config: the plugin lives only in the store,
# and the yt-dlp config names that store path. Bumping the version below moves both halves
# together, which is why they share one `version` and one `src`.
#
# Bound to loopback, by patch. The server takes only -p/--port; it has no bind address
# option and hardcodes `host: "::"`, so it answers on every interface. That matters here
# specifically because network/tailscale.nix puts tailscale0 in firewall.trustedInterfaces,
# so the ordinary firewall never sees tailnet traffic and any device on the tailnet could
# drive this box into minting tokens from its IP. The LAN is already covered (4416 is not in
# allowedTCPPorts), but the tailnet is not, so postPatch rewrites both the primary bind and
# the IPv4 fallback to 127.0.0.1. Upstream's own comment says they intend to bind localhost
# in their next major version; drop the patch when they do.
#
# Started on demand, not at login. There is deliberately no wantedBy: the `yt` function in
# dev/shell/zsh.nix starts this unit before a download and stops it after, so the service is
# only alive while something is actually downloading and nothing is left listening the rest
# of the time. ExecStartPost blocks until the port answers, so `systemctl start` returning
# means the server is genuinely ready and yt-dlp cannot race ahead of it.
#
# Merges into flake.modules.homeManager.yt-dlp beside media/yt-dlp.nix, so it is gated on the
# same cli role and travels with the downloader it exists to serve.
{
  flake.modules.homeManager.yt-dlp =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      version = "1.3.2";

      src = pkgs.fetchFromGitHub {
        owner = "Brainicism";
        repo = "bgutil-ytdlp-pot-provider";
        tag = version;
        hash = "sha256-vlhuw0Ci/xfPgLxjeW7E+Pz9Fo6yeME3cyVRf8NAAPU=";
      };

      # The token minter. buildNpmPackage fixes the whole npm closure by hash, so no
      # registry access happens at build or run time. package.json has no "build" script
      # (only lint/format), hence dontNpmBuild plus an explicit tsc invocation.
      server = pkgs.buildNpmPackage {
        pname = "bgutil-pot-provider";
        inherit version src;
        sourceRoot = "${src.name}/server";
        npmDepsHash = "sha256-hpXVvhJm66+ETJdGAbEa/QZ4rxOYBD8RJqSItlNpoOg=";

        # Force loopback. See the header: no CLI option exists for this.
        postPatch = ''
          substituteInPlace src/main.ts \
            --replace-fail 'host: "::"' 'host: "127.0.0.1"' \
            --replace-fail 'host: "0.0.0.0"' 'host: "127.0.0.1"'
        '';

        # node-canvas is a native addon and needs its C libraries at build time.
        nativeBuildInputs = with pkgs; [
          pkg-config
          python3
          makeWrapper
        ];
        buildInputs = with pkgs; [
          cairo
          pango
          libjpeg
          giflib
          librsvg
          pixman
        ];

        dontNpmBuild = true;
        buildPhase = ''
          runHook preBuild
          npx tsc
          runHook postBuild
        '';

        installPhase = ''
          runHook preInstall
          mkdir -p $out/lib/bgutil-pot
          cp -r build node_modules $out/lib/bgutil-pot/
          makeWrapper ${lib.getExe pkgs.nodejs} $out/bin/bgutil-pot-server \
            --add-flags $out/lib/bgutil-pot/build/main.js
          runHook postInstall
        '';
      };

      # The yt-dlp side: plain Python, nothing to compile.
      #
      # The nesting is the part to get right. --plugin-dirs names a directory holding
      # plugin *packages*, not a package itself: candidate_plugin_paths() in yt_dlp's
      # plugins.py iterates the children of what it is given and looks for yt_dlp_plugins/
      # inside each one. Point it straight at a directory that *is* yt_dlp_plugins/ and it
      # looks for yt_dlp_plugins/yt_dlp_plugins/, finds nothing, and reports "Plugin
      # directories: none" with no warning that a path it was handed came up empty. So the
      # package gets its own subdirectory and $out is the container.
      plugin = pkgs.runCommand "bgutil-ytdlp-plugin-${version}" { } ''
        mkdir -p $out/bgutil
        cp -r ${src}/plugin/yt_dlp_plugins $out/bgutil/
      '';
    in
    {
      config = lib.mkIf osConfig.my.roles.cli {
        programs.yt-dlp.settings = {
          # Where the plugin lives. A store path, so it changes with the pin and never
          # goes stale in the home directory.
          plugin-dirs = "${plugin}";
          # Pin the client, because the token and the stream URLs have to come from the
          # same one. Left to its own devices yt-dlp mints a token for web_safari and then
          # picks android_vr streams, which that token does not cover, so every download
          # 403s exactly as it did with no provider at all. mweb is the client that both
          # accepts a bgutil token and still hands out real https URLs: it offers the whole
          # ladder from 144p to 2160p plus the audio-only formats, so `yt`, `yt 1080`,
          # `yt max` and `yt audio` are all served from it.
          #
          # The alternatives were measured on the same video and none survive: web_safari
          # and web are SABR-only and expose no usable formats, tv answers "the page needs
          # to be reloaded", and -android_vr leaves nothing selectable. Without the token
          # mweb keeps only format 18, the 360p muxed stream, so the server below is
          # required for anything above 360p rather than an optimisation.
          extractor-args = "youtube:player_client=mweb";
        };

        systemd.user.services.bgutil-pot = {
          Unit = {
            Description = "PO token provider for yt-dlp (bgutil ${version})";
            Documentation = "https://github.com/Brainicism/bgutil-ytdlp-pot-provider";
          };
          Service = {
            Type = "simple";
            ExecStart = "${server}/bin/bgutil-pot-server --port 4416";
            # Block until the port actually answers, so `systemctl start` returning means
            # ready. Any HTTP status counts: curl exits 0 once it has connected, and the
            # server replies 400 to a bare GET, which is a perfectly good liveness signal.
            # A unit gets no useful PATH, so every binary here is a full store path and the
            # loop is bash arithmetic rather than seq. Ten seconds of headroom, then fail
            # loudly instead of letting yt-dlp start against a dead port.
            ExecStartPost = ''
              ${lib.getExe pkgs.bash} -c 'for ((i = 0; i < 100; i++)); do ${lib.getExe pkgs.curl} -s -o /dev/null http://127.0.0.1:4416/ && exit 0; ${pkgs.coreutils}/bin/sleep 0.1; done; exit 1'
            '';
            Restart = "no";

            # It talks to Google and nothing else, and holds no state worth keeping.
            PrivateTmp = true;
            ProtectSystem = "strict";
            ProtectHome = true;
            NoNewPrivileges = true;
            RestrictAddressFamilies = "AF_INET AF_INET6";
          };
          # No Install/wantedBy on purpose: `yt` starts and stops this. See the header.
        };
      };
    };
}
