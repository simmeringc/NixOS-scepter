# Claude Desktop, repackaged from the official Linux beta .deb (Anthropic's apt repo;
# nixpkgs has no claude-desktop yet). Standard Electron-deb treatment: dpkg-extract,
# autoPatchelf against the usual Chromium runtime set, wrap. Consumed by
# claude-desktop.nix beside this file via callPackage; swap for the nixpkgs package
# and delete this file once one exists.
#
# Version bumps are manual (the apt repo's auto-update path does not apply here):
#   curl -fsSL https://downloads.claude.ai/claude-desktop/apt/stable/dists/stable/main/binary-amd64/Packages \
#     | grep -E '^(Version|SHA256):' | paste - - | sort -V | tail -1
# then update version + hash (nix hash convert --hash-algo sha256 --to sri <hex>).
#
# Notes:
#   - chrome-sandbox ships non-suid; Chromium falls back to the user-namespace
#     sandbox, which NixOS allows by default.
#   - resources/ bundles Cowork's VM helpers (virtiofsd, smol-bin image); they are
#     patched but qemu/ovmf (the deb's Recommends) are not pulled in. Install those
#     only if Cowork's sandboxed mode is actually wanted.
#   - Wayland is forced, not hinted, per the bitwarden/tradingview precedent
#     (--ozone-platform=auto picked x11 under niri when tested there).
{
  lib,
  stdenv,
  fetchurl,
  dpkg,
  autoPatchelfHook,
  makeWrapper,
  wrapGAppsHook3,
  alsa-lib,
  atk,
  at-spi2-core,
  cairo,
  cups,
  dbus,
  expat,
  glib,
  gtk3,
  libcap_ng,
  libdrm,
  libgbm,
  libglvnd,
  libnotify,
  libseccomp,
  libsecret,
  libuuid,
  libx11,
  libxcb,
  libxcomposite,
  libxdamage,
  libxext,
  libxfixes,
  libxkbcommon,
  libxrandr,
  libxtst,
  nspr,
  nss,
  pango,
  pipewire,
  pulseaudio,
  systemd,
  wayland,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "claude-desktop";
  version = "1.26832.0";

  src = fetchurl {
    url = "https://downloads.claude.ai/claude-desktop/apt/stable/pool/main/c/claude-desktop/claude-desktop_${finalAttrs.version}_amd64.deb";
    hash = "sha256-K8bw1BCbtDswdpbhEo31P785PvmPlHp4aZSGQkUCRdc=";
  };

  nativeBuildInputs = [
    dpkg
    autoPatchelfHook
    makeWrapper
    wrapGAppsHook3
  ];

  buildInputs = [
    alsa-lib
    atk
    at-spi2-core
    cairo
    cups
    dbus
    expat
    glib
    gtk3
    libcap_ng
    libdrm
    libgbm
    libseccomp
    libsecret
    libuuid
    libx11
    libxcb
    libxcomposite
    libxdamage
    libxext
    libxfixes
    libxkbcommon
    libxrandr
    libxtst
    nspr
    nss
    pango
    stdenv.cc.cc.lib
  ];

  # dlopened at runtime, not in any DT_NEEDED; autoPatchelf adds these to the rpath.
  runtimeDependencies = [
    (lib.getLib systemd)
    libglvnd
    libnotify
    pipewire
    pulseaudio
    wayland
  ];

  # Not dpkg -x: the deb carries chrome-sandbox with a setuid mode bit that tar cannot
  # apply inside the build sandbox. Strip modes on extraction; the suid helper is dead
  # weight anyway (see the chrome-sandbox note above).
  unpackPhase = ''
    runHook preUnpack
    dpkg-deb --fsys-tarfile $src | tar -x --no-same-owner --no-same-permissions
    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out/bin $out/share
    cp -r usr/lib $out/lib
    cp -r usr/share/applications usr/share/icons $out/share/
    runHook postInstall
  '';

  # The .desktop Exec stays a bare "claude-desktop %U": resolved via PATH to this
  # wrapper, so the file needs no store-path substitution. gappsWrapperArgs is folded
  # in by hand (dontWrapGApps) so the binary is wrapped exactly once.
  dontWrapGApps = true;
  preFixup = ''
    makeWrapper $out/lib/claude-desktop/claude-desktop $out/bin/claude-desktop \
      "''${gappsWrapperArgs[@]}" \
      --add-flags "--ozone-platform=wayland --enable-features=UseOzonePlatform"
  '';

  meta = {
    description = "Desktop application for Claude.ai (official Linux beta)";
    homepage = "https://claude.ai";
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
    mainProgram = "claude-desktop";
  };
})
