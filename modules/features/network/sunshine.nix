# Sunshine: remote desktop as a game stream. The GPU encodes this machine's screen and a
# Moonlight client (the Mac) decodes it in hardware, so a remote session behaves like a
# local one instead of like VNC. Pairs with network/tailscale.nix the same way mosh does:
# Tailscale is the private path, Sunshine is what travels over it.
#
# Enabled per host with my.network.sunshine.enable (mirrors the tailscale toggle).
# First run needs three manual steps, none of which Nix can do: open
# https://localhost:47990 on THIS machine to set the web UI login, set Output Name to the
# real monitor (see the landmine below), then enter Moonlight's pairing PIN.
# See README.md §9.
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
          # override an NVIDIA-only box has no hardware encoder at all: NVIDIA's VAAPI driver
          # is decode-only, so sunshine would fall back to software x264 and cannot keep up
          # with a 4K screen. Costs a local build (~1 GiB of CUDA to fetch, then sunshine
          # compiles), which is why the first rebuild after enabling this is slow.
          package = pkgs.sunshine.override { cudaSupport = true; };

          # Reachable over the tailnet ONLY. tailscale.nix already puts tailscale0 in
          # networking.firewall.trustedInterfaces, so the stream works from any tailnet peer
          # while the LAN and the internet see nothing. Sunshine itself binds 0.0.0.0, so the
          # firewall is the whole of the protection. Do NOT set this true: these ports carry
          # the web UI and a handshake that is unauthenticated until a client pairs.
          openFirewall = false;
        };

        # The upstream module enables avahi with mkDefault so Moonlight can find this host by
        # mDNS on the local network. Turned off here for two reasons: over the tailnet you add
        # the host by its 100.x address anyway, and switching it on is not free. It opens UDP
        # 5353 to the LAN, runs a responder daemon, and pulls in cups-browsed alongside the
        # already-enabled CUPS. Nothing else in this config wants avahi. Flip to true if you
        # decide same-LAN autodiscovery is worth those three. Sunshine logs a harmless
        # "Failed to create client: Daemon not running" at startup as a result: that is its
        # avahi client finding no daemon to publish to, not a fault in the stream.
        services.avahi.enable = false;

        # Left deliberately unset: services.sunshine.settings and .applications. Setting
        # either one renders a read-only config file and disables configuration from the web
        # UI, which is where the encoder, bitrate, and output are actually tuned. That is
        # app-managed state per README.md §6.3, so it stays in ~/.config/sunshine.
        #
        # LANDMINE, and the reason a display pick is a required first-run step: sunshine
        # captures whichever wl_output enumerates first. On this host that is Virtual-1, the
        # 1024x768 vkms output the niri desktops plugin parks windows on
        # (desktop/niri/niri-desktops/), not the real monitor. Left alone, a client connects
        # and gets a blank 1024x768 screen. Fix it in the web UI: Audio/Video, the field
        # labelled "Display Id" (the output_name key), set to the string DP-3. That field's
        # help text asks for a number, which is stale X11 boilerplate. The wayland grabber
        # matches the xdg_output name first and only falls back to an index (wlgrab.cpp), and
        # a name survives hotplug reordering where an index does not.
        #
        # capSysAdmin is also left off. It exists for sunshine's DRM/KMS capture path, which
        # this host does not take: niri implements wlr-screencopy and linux-dmabuf, so
        # sunshine's wayland grabber handles capture unprivileged. Confirm after any niri or
        # sunshine update that the log still says "Screencasting with Wayland's protocol"; if
        # it falls back to KMS, capture breaks until capSysAdmin is set true.
      };
    };
}
