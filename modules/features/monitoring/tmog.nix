# TMOG Task Manager: Dave Plummer's port of the original Windows Task Manager to Linux
# (tmog.org, first public drop 2026-08-22). Qt6 native monitor with per-core meters, a
# process table, thermals, and disk/network graphs. The GUI counterpart to btop.nix on
# the same question; nvtop.nix keeps the GPU-specific view and filelight.nix the disk one.
#
# Not in nixpkgs (released the day this landed), and upstream ships prebuilt binaries
# only. Packaged from the AppImage with appimageTools.wrapType2 rather than the .deb +
# autoPatchelfHook route buzz.nix takes, because the trade-off runs the other way here:
# this AppImage bundles its entire Qt6 + FFmpeg + PulseAudio tree, so patching would mean
# stripping those bundles out to re-link against nixpkgs copies for no gain. The FHS
# sandbox only has to let the libraries it already carries find each other.
#
# Upstream has no versioned URL: every release overwrites the same /downloads path, so the
# pinned hash is the only version marker. It pins safely but SILENTLY. Nix re-downloads only
# when the fetch output is missing from the store, and the extracted copy stays in the system
# closure, so a new upstream build is never noticed and never fails: this stays on 0.1.1
# until bumped by hand. The binary carries no update checker either. The only signal is the
# HTTP header, which read `Sat, 22 Aug 2026 18:47:53 GMT` when this was packaged:
#   curl -sI https://tmog.org/downloads/TMOG-Task-Manager-Linux-x86_64.AppImage | grep -i last-modified
# To bump, take the version from the .desktop entry's X-AppImage-Version and the hash from
#   nix store prefetch-file https://tmog.org/downloads/TMOG-Task-Manager-Linux-x86_64.AppImage
#
# Gated on the graphical role (GUI app); reads it via osConfig. See profiles/profiles.nix.
{
  flake.modules.homeManager.tmog =
    {
      osConfig,
      lib,
      pkgs,
      ...
    }:
    let
      pname = "tmog-task-manager";
      version = "0.1.1";

      src = pkgs.fetchurl {
        url = "https://tmog.org/downloads/TMOG-Task-Manager-Linux-x86_64.AppImage";
        hash = "sha256-C68GRpfWdzKADWMVZEaX7BU7jlBqUXMwTIXzMLLb5tI=";
      };

      # Unpacked copy of the same AppImage, used only to lift out the launcher entry and
      # icon theme. The wrapper below runs the AppImage itself, not this tree.
      contents = pkgs.appimageTools.extract { inherit pname version src; };

      tmog = pkgs.appimageTools.wrapType2 {
        inherit pname version src;

        # wrapType2 installs the binary alone, as $out/bin/${pname}. Upstream's entry
        # already reads Exec=tmog-task-manager and Icon=tmog-task-manager, which is
        # exactly what pname names the wrapper and the icon files, so it drops in
        # unedited and the app appears in the launcher like any other.
        extraInstallCommands = ''
          install -Dm444 ${contents}/com.tmog.taskmanager.desktop \
            -t $out/share/applications
          cp -r ${contents}/usr/share/icons $out/share/
        '';
      };
    in
    {
      config = lib.mkIf osConfig.my.roles.graphical {
        home.packages = [ tmog ];
      };
    };
}
