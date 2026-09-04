# Sunshine: remote desktop as a game stream. The GPU encodes this machine's screen and a
# Moonlight client decodes it in hardware, so a remote session behaves like a local one
# instead of like VNC. Pairs with network/tailscale.nix the same way mosh does: Tailscale
# is the private path, Sunshine is what travels over it.
#
# Enabled per host with my.network.sunshine.enable (mirrors the tailscale toggle).
#
# Why each setting below is what it is, and what was rejected on the way, is
# subsystems/remote-desktop/2026-08-17_sunshine-design.md. First-run pairing is
# subsystems/remote-desktop/2026-08-17_pairing-runbook.md. Only the whys that stop someone breaking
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
          # Load-bearing with rendering pinned to the 5080: capture is on the
          # NVIDIA card, so NVENC is the encoder actually in use, not a maybe.
          package = pkgs.sunshine.override { cudaSupport = true; };

          # Reachable over the tailnet ONLY. Sunshine binds 0.0.0.0, and tailscale.nix puts
          # tailscale0 in networking.firewall.trustedInterfaces, so the firewall is the whole
          # of the protection. Do NOT set this true: these ports carry the web UI and a
          # handshake that is unauthenticated until a client pairs.
          openFirewall = false;
        };

        # The streamed output: DP-2, carrying a WOIEYEK 4K120 dummy plug behind an active
        # DP-to-HDMI 2.1 adapter (the 120 Hz chain; the 5080's HDMI port carries the TV).
        # The plug's EDID EEPROM was reflashed on 2026-08-20 so that 3456x2234@60
        # (CVT-RB, 498.5 MHz) is its preferred mode — the 16" MacBook Pro's FULL panel,
        # notch rows included (deliberate: more space, and the notch only occludes the
        # top-center strip), giving Moonlight 1:1 pixels fullscreen. Sunshine streams THIS
        # output instead of mirroring DP-3 (output_name = DP-2 in sunshine.conf), so a
        # session never resizes the LG and the stream has no bars on the client.
        # config.kdl gives it scale 2.0 and parks it out of pointer reach; the prep
        # command in sunshine.conf snaps it adjacent to DP-3 per session.
        #
        # No video= force and no drm.edid_firmware: nvidia-drm rejects EVERY mode absent
        # from the sink's EDID (custom modelines, cmdline modes, all of it — verified live
        # 2026-08-20, a 71 MHz test mode failed the same way as 3456x2234), so the mode
        # lives in the plug itself. The flasher and both EDID images (factory backup and
        # patched) are subsystems/remote-desktop/2026-08-20_flash-plug-edid.py and the
        # .bin files beside it. If the plug is ever replaced, reflash the new one.

        # Capture has to allocate on the SAME GPU niri renders on. That is
        # the RTX 5080 (config.kdl pins render-drm-device to PCI 01:00.0), so the NVIDIA GBM
        # environment hardware/nvidia.nix exports session-wide is exactly right and no
        # UnsetEnvironment is needed anymore. Before the flip, rendering was on the AMD iGPU
        # and those env vars made GBM refuse the AMD fd ("Failed to create GBM device"); if
        # rendering ever moves off the NVIDIA card again, that unset comes back.
        #
        # The other half is adapter_name in the web UI, pinned to the 5080 by the same
        # by-path symlink config.kdl uses (/dev/dri/by-path/pci-0000:01:00.0-render), which
        # is app-managed state. A wrong adapter_name is a client connected to a black screen
        # with working audio and input, since neither audio nor input touches capture. See
        # the runbook.

        # Pin the stream's audio capture so no mixer can silently break lane isolation.
        # Sunshine records its own per-session sink by name, which is what makes the Mac
        # one output lane among the others. But any PulseAudio-protocol move against that
        # record stream - pavucontrol's Recording dropdown, even RE-selecting the entry it
        # is already on - converts the pin into "follow the default sink" (PulseAudio
        # semantics: moving a stream to the current default means "unset preference",
        # written as target.node -1), and from then on every lane also plays to the Mac.
        # node.dont-reconnect makes pipewire-pulse refuse such moves outright (checked
        # before any metadata write in pulse-server.c, verified against 1.6.8), and the
        # state.restore-* opt-outs keep WirePlumber from ever remembering one. The full
        # capture model is subsystems/remote-desktop/2026-08-17_sunshine-design.md; the
        # runtime watchdog and repair live in the Device Manager (lanes, stream-repin).
        #
        # MATCH THE CLIENT, NOT THE STREAM. This matched `media.name = sunshine-record`
        # until 2026-08-26 and therefore matched nothing, so the guard above was never
        # armed and every claim about it was untested. `pulse.rules` are evaluated
        # against a pulse CLIENT's properties when it connects, before any stream of its
        # exists - every example in the stock pipewire-pulse.conf matches client.name,
        # application.name or application.process.binary, and none matches a per-stream
        # key. Proof it was inert: with the rule loaded and merged (confirmed in
        # `pw-config -n pipewire-pulse.conf list`), NONE of the three properties below
        # appeared on the live capture stream, and clearing the poisoned metadata by hand
        # saw it rewritten 2 seconds later, twice, with nobody touching a mixer. The
        # rewriter is Sunshine's own client: clearing the override makes WirePlumber
        # re-link the capture to its sink, that re-link is a move to what is currently
        # the default sink, and PulseAudio spells that "unset preference" - so the repair
        # triggered the damage and stream-repin could never hold while the stream sink
        # was default. `application.name` is a client property and is present (verified
        # on the live client), so the props reach the streams that client opens.
        services.pipewire.extraConfig.pipewire-pulse."50-sunshine-capture-pin" = {
          "pulse.rules" = [
            {
              matches = [ { "application.name" = "sunshine"; } ];
              actions = {
                update-props = {
                  "node.dont-reconnect" = true;
                  "state.restore-props" = false;
                  "state.restore-target" = false;
                };
              };
            }
          ];
        };

        # Classify Sunshine's injected pointer as a trackball so niri can give the stream its
        # own scroll direction. It is not a trackball; this is the only way to reach it.
        #
        # niri has no per-device input config (the nodes valid under `input` are
        # keyboard/touchpad/mouse/trackball/trackpoint/tablet/touch plus globals), so
        # natural-scroll written under `mouse` would also flip the MX Master and the Terra
        # Pro on the desk, which are correct as they are. What niri DOES do is pick the block
        # by udev classification -- ID_INPUT_TRACKBALL and ID_INPUT_POINTINGSTICK are both
        # read out of the device's properties. Retagging here hands the stream the otherwise
        # unused `trackball` block in desktop/niri/config.kdl, where the direction is set.
        #
        # Sunshine names its uinput devices "<kind> passthrough". The match is EXACT so it
        # takes only the relative pointer: "Mouse passthrough (absolute)" is a second device
        # and carries no wheel. ID_INPUT_MOUSE is cleared in the same rule because a device
        # holding both tags is ambiguous, and which one wins is niri's business, not ours.
        #
        # extraRules lands in 99-local.rules, which sorts after the 60-input-id.rules builtin
        # that sets ID_INPUT_MOUSE in the first place. Ordering earlier would be overwritten.
        #
        # The tag also moves libinput's pointer-acceleration defaults for this device off the
        # mouse ones. If the streamed pointer ever feels wrong, correct it in the same
        # `trackball` block rather than by removing this rule.
        services.udev.extraRules = ''
          ACTION=="add|change", SUBSYSTEM=="input", KERNEL=="event[0-9]*", ATTRS{name}=="Mouse passthrough", ENV{ID_INPUT_TRACKBALL}="1", ENV{ID_INPUT_MOUSE}=""
        '';

        # The upstream module enables avahi with mkDefault for mDNS discovery. Turned off:
        # over the tailnet the host is added by its 100.x address, and enabling it opens UDP
        # 5353 to the LAN, runs a responder daemon, and pulls in cups-browsed beside the
        # existing CUPS. Nothing else in this config wants avahi. The resulting startup line
        # "Failed to create client: Daemon not running" is that absence, not a stream fault.
        services.avahi.enable = false;

        # services.sunshine.settings and .applications stay unset: setting either renders a
        # read-only config file and locks the web UI out of the encoder, bitrate and display
        # pick. App-managed state, left to the app.
        #
        # LANDMINE, twice over, and both fixes are manual first-run steps in the runbook.
        # Sunshine auto-picks BOTH the captured output and the render GPU by enumerating and
        # taking the first hit. The parking output of the niri desktops plugin (DP-1,
        # my.desktop.niri.parkingOutput) is forced always-connected, so a first-
        # hit walk can land on it instead of DP-3: output_name must stay pinned to DP-3.
        # The render-device half is less hostile than in the vkms days (DP-1 lives on the
        # same card that renders), but adapter_name stays pinned anyway; auto-detect walking
        # /dev/dri/card* in readdir order is how the original black screen happened.
        #
        # An always-connected invisible connector is a standing property of this machine:
        # anything that walks outputs, cards or connectors and takes the first hit can land
        # on it. voxtype did too.
        #
        # capSysAdmin stays off. It exists for the DRM/KMS capture path, which this host does
        # not take: niri implements wlr-screencopy and linux-dmabuf, so capture runs
        # unprivileged. After a niri or sunshine update, confirm the log still says
        # "Screencasting with Wayland's protocol". If it falls back to KMS, capture breaks
        # until capSysAdmin is set true.
      };
    };

  # Bring Sunshine's per-session sinks up at the same 50% every other output starts at.
  #
  # Sunshine creates its three null sinks fresh per session and makes the stereo one the
  # DEFAULT, so during a session it is what the bar reads and what the volume keys move.
  # It comes up at 1.0 while every real output comes up at 50%, because
  # `device.routes.default-sink-volume` (audio/pipewire.nix) applies to a device ROUTE and a
  # null sink has none. So every reconnect jumped the volume to 100, and any level set by
  # hand vanished with the sink it was set on. The tell is the two surround sinks nobody
  # ever touches sitting at 1.00 while the stereo one carries whatever it was last dragged
  # to.
  #
  # A watcher rather than config, because there is nowhere to declare it. WirePlumber has no
  # rule section that sets a node's volume, `pulse.rules` are matched per CLIENT and both the
  # sinks and the capture stream come from the same one (so a volume there would land on the
  # capture too), and the sinks do not exist yet when the session's prep commands run.
  #
  # All three are normalised, not just the stereo: which one Sunshine promotes to default
  # depends on the layout the client negotiates, and a surround client would hit the same
  # 1.0. Setting a volume neither blocks nor unloads them, so the "never touch the two
  # surround sinks" constraint in the design doc is intact -- that one is about their
  # existence, which Sunshine counts.
  flake.modules.homeManager.sunshine =
    {
      osConfig,
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # The verified sunshine.conf, the same block the pairing runbook records
      # (subsystems/remote-desktop/2026-08-17_pairing-runbook.md, which is the ledger).
      # Sunshine's web UI writes this file, so it is app state and was never in
      # the repo; the 2026-09-03 reinstall's empty home came up with a 0-byte file, which
      # means "auto": the parking output, no adapter pin, the portal consent dialog at
      # every start. Seeded when the file is absent or empty, never overwritten, so the
      # web UI and `device-manager stream-output` keep owning it afterwards. The resting
      # coordinates in global_prep_cmd repeat in config.kdl and device-manager.sh and the
      # four copies move together.
      confSeed = pkgs.writeText "sunshine.conf" ''
        output_name = DP-2
        adapter_name = /dev/dri/by-path/pci-0000:01:00.0-render
        encoder = nvenc
        global_prep_cmd = [{"do":"/run/current-system/sw/bin/device-manager stream-gate DP-2"},{"do":"/run/current-system/sw/bin/niri msg output DP-2 position set -- -1728 161","undo":"/run/current-system/sw/bin/niri msg output DP-2 position set 20000 22000"}]
        capture = wlr
      '';

      # 0.50 is what wpctl prints and takes; the 0.125 in pipewire.nix is the same level
      # expressed linearly (0.5^3). Comparing against the printed string keeps this
      # idempotent, which matters because pw-mon repeats the property on every change.
      normalizeStreamSinks = pkgs.writeShellApplication {
        name = "sunshine-sink-volume";
        runtimeInputs = [
          pkgs.pipewire # pw-dump, pw-mon
          pkgs.wireplumber # wpctl
          pkgs.jq
          pkgs.gawk
          pkgs.coreutils
        ];
        text = ''
          target="0.50"

          apply() {
            pw-dump 2>/dev/null | jq -r '
              .[] | select(.info.props."media.class" == "Audio/Sink")
                  | select(.info.props."node.name" // "" | startswith("sink-sunshine-"))
                  | .id
            ' | while read -r id; do
              cur="$(wpctl get-volume "$id" 2>/dev/null | awk '{print $2}')"
              [ "$cur" = "$target" ] && continue
              wpctl set-volume "$id" "$target" 2>/dev/null || true
              echo "sunshine-sink-volume: node $id $cur -> $target"
            done
          }

          # Catch sinks that already exist (a restart mid-session).
          apply

          # pw-mon prints an object's FULL property block under every event header, not just
          # `added:`. A volume change is a `changed:` event on the sink, so its property dump
          # carries the node.name line too. The first version matched the name alone and so
          # re-applied 0.50 within 0.3 s of every slider move for as long as a session was
          # up (journal: `node 90 0.72 -> 0.50` a dozen times in four seconds of dragging).
          # Tracking the header and acting only under `added:` restricts this to the three
          # sink creations per session start, which is all it was ever meant to catch.
          ev=""
          pw-mon 2>/dev/null | while read -r line; do
            case "$line" in
              added:|changed:|removed:)
                ev="$line"
                ;;
              *'node.name = "sink-sunshine-'*)
                [ "$ev" = "added:" ] || continue
                # The add event can land a hair before WirePlumber has finished with the
                # node; a beat here is cheaper than a retry loop.
                sleep 0.3
                apply
                ;;
            esac
          done
        '';
      };
    in
    {
      config = lib.mkIf (osConfig.my.network.sunshine.enable or false) {
        # Absolute path from config.home.homeDirectory rather than $HOME: activation runs
        # under `set -u` and an unset HOME aborts the whole switch.
        home.activation.sunshineConfSeed = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          conf="${config.home.homeDirectory}/.config/sunshine/sunshine.conf"
          if [ ! -s "$conf" ]; then
            ${pkgs.coreutils}/bin/mkdir -p "$(${pkgs.coreutils}/bin/dirname "$conf")"
            ${pkgs.coreutils}/bin/install -m 0644 ${confSeed} "$conf"
          fi
        '';

        systemd.user.services.sunshine-sink-volume = {
          Unit = {
            Description = "Hold Sunshine's stream sinks at the default output volume";
            PartOf = [ "graphical-session.target" ];
            # Explicit target ordering, same reason as the voxtype units: it prevents the
            # implicit reverse edge that creates an ordering cycle.
            After = [ "graphical-session.target" ];
          };
          Install.WantedBy = [ "graphical-session.target" ];
          Service = {
            ExecStart = "${normalizeStreamSinks}/bin/sunshine-sink-volume";
            Restart = "on-failure";
            RestartSec = 3;
          };
        };
      };
    };
}
