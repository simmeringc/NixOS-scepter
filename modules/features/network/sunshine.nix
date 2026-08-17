# Sunshine: remote desktop as a game stream. The GPU encodes this machine's screen and a
# Moonlight client decodes it in hardware, so a remote session behaves like a local one
# instead of like VNC. Pairs with network/tailscale.nix the same way mosh does: Tailscale
# is the private path, Sunshine is what travels over it.
#
# Enabled per host with my.network.sunshine.enable (mirrors the tailscale toggle).
#
# Why each setting below is what it is, and what was rejected on the way, is
# subsystems/remote-desktop/2026-08-17_sunshine-design.md. First-run pairing is
# subsystems/remote-desktop/pairing-runbook.md. Only the whys that stop someone breaking
# this are repeated here.
{
  flake.modules.nixos.sunshine =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      cfg = config.my.network.sunshine;
    in
    {
      options.my.network.sunshine.enable =
        lib.mkEnableOption "Sunshine game-stream host (remote desktop for Moonlight clients)";

      config = lib.mkIf cfg.enable {
        services.sunshine = {
          enable = true;

          # NVENC. nixpkgs builds sunshine with SUNSHINE_ENABLE_CUDA=false unless the global
          # config.cudaSupport is set, which it is not here (base/nix.nix). Without this
          # override an NVIDIA-only box has no hardware encoder at all, because NVIDIA's
          # VAAPI driver is decode-only, and falls back to software x264 that cannot keep up
          # with a 4K screen. Costs a local build, which is why enabling this rebuilds slowly.
          package = pkgs.sunshine.override { cudaSupport = true; };

          # Reachable over the tailnet ONLY. Sunshine binds 0.0.0.0, and tailscale.nix puts
          # tailscale0 in networking.firewall.trustedInterfaces, so the firewall is the whole
          # of the protection. Do NOT set this true: these ports carry the web UI and a
          # handshake that is unauthenticated until a client pairs.
          openFirewall = false;
        };

        # Capture has to allocate on the SAME GPU niri renders on, and that is the AMD iGPU,
        # not the NVIDIA card (desktop/niri/config.kdl pins render-drm-device to PCI 10:00.0
        # so the vkms parking output keeps working). hardware/nvidia.nix exports these three
        # session-wide, which makes GBM refuse an AMD fd and kills capture with "Failed to
        # create GBM device". Unset them for this service only; the session keeps them.
        #
        # The other half of this fix is adapter_name in the web UI, pinned to the iGPU by the
        # same by-path symlink config.kdl uses, which is app-managed state. Get either half
        # wrong and the client connects to a black screen with working audio and input, since
        # neither audio nor input touches capture. See the runbook.
        systemd.user.services.sunshine.serviceConfig.UnsetEnvironment =
          "GBM_BACKEND __GLX_VENDOR_LIBRARY_NAME LIBVA_DRIVER_NAME";

        # The upstream module enables avahi with mkDefault for mDNS discovery. Turned off:
        # over the tailnet the host is added by its 100.x address, and enabling it opens UDP
        # 5353 to the LAN, runs a responder daemon, and pulls in cups-browsed beside the
        # existing CUPS. Nothing else in this config wants avahi. The resulting startup line
        # "Failed to create client: Daemon not running" is that absence, not a stream fault.
        services.avahi.enable = false;

        # services.sunshine.settings and .applications stay unset: setting either renders a
        # read-only config file and locks the web UI out of the encoder, bitrate and display
        # pick. App-managed state per README.md §6.3.
        #
        # LANDMINE, twice over, and both fixes are manual first-run steps in the runbook.
        # Sunshine auto-picks BOTH the captured output and the render GPU by enumerating and
        # taking the first hit, and on this host both land on the vkms parking output of the
        # niri desktops plugin (desktop/niri/niri-desktops/): Virtual-1 as the output, and
        # its card as the render device, which resolves to the idle AMD iGPU and then fails
        # GBM against the session's nvidia backend. Symptom of the second one is a connected
        # client with working input and a black screen.
        #
        # Virtual-1 is enumerated early and always reports connected, so anything here that
        # walks outputs, cards or connectors and takes the first one hits it. voxtype did
        # too. Treat it as a property of this machine.
        #
        # capSysAdmin stays off. It exists for the DRM/KMS capture path, which this host does
        # not take: niri implements wlr-screencopy and linux-dmabuf, so capture runs
        # unprivileged. After a niri or sunshine update, confirm the log still says
        # "Screencasting with Wayland's protocol". If it falls back to KMS, capture breaks
        # until capSysAdmin is set true.
      };
    };
}
