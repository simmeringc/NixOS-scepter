# way-secure, packaged from sourcehut (not in nixpkgs). Creates a Wayland
# security-context socket (security_context_v1): any client connecting through it is
# marked restricted by niri, which then withholds the privileged protocols
# (data-control clipboard sniffing, screencopy, virtual keyboard/pointer). One of the
# six gates of the application door; consumed by confinement.nix beside this file via
# callPackage. Swap for the nixpkgs package and delete this file if one appears.
#
# Pinned to a rev past the v0.2.0 tag for the --socket-path flag (create the socket
# itself, no s6 socket-binder needed). Upstream's Cargo.toml still says 0.1.0 at this
# rev; the version below follows the tag, not that stale field.
{
  rustPlatform,
  fetchgit,
  lib,
}:
rustPlatform.buildRustPackage {
  pname = "way-secure";
  version = "0.2.0-unstable-2026-08-18";

  src = fetchgit {
    url = "https://git.sr.ht/~whynothugo/way-secure";
    rev = "51ff3bb4f30305e698d95d8d0dfcb79982f602b6";
    hash = "sha256-fyoSNS2R+Pr8xQEUj7rkFKCfrQ95VeH+nwaLCLNNfpw=";
  };

  cargoHash = "sha256-QzPJPUQjwAtqJiCqQM8lmtdxQDOLTsZrIIpjkyKNDNI=";

  # The Makefile also installs a prebuilt man page; buildRustPackage only installs the
  # binary, which is all the confinement service needs.

  meta = {
    description = "Helper to create Wayland security contexts via security_context_v1";
    homepage = "https://git.sr.ht/~whynothugo/way-secure";
    license = lib.licenses.isc;
    mainProgram = "way-secure";
  };
}
