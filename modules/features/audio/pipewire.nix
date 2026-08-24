# Audio via PipeWire (replacing PulseAudio). Gated on the graphical role: a desktop wants
# sound, a headless server does not. See modules/features/profiles/profiles.nix.
{
  flake.modules.nixos.audio =
    { config, lib, ... }:
    {
      config = lib.mkIf config.my.roles.graphical {
        services.pulseaudio.enable = false; # PipeWire replaces it; both enabled = broken audio
        security.rtkit.enable = true; # lets PipeWire acquire realtime priority (avoids xruns)
        services.pipewire = {
          enable = true;
          alsa.enable = true;
          alsa.support32Bit = true;
          pulse.enable = true;
          # jack.enable = true;
        };

        # Do NOT remember per-application stream volume and mute across sessions.
        #
        # WirePlumber saves those props keyed by application.name, not per stream
        # (~/.local/state/wireplumber/stream-properties holds entries like
        # "Output/Audio:application.name:Chromium"), and restores them onto every NEW stream
        # the app opens. That is fine when a human sets a volume, and actively wrong here,
        # because two features on this machine change stream volume and mute
        # PROGRAMMATICALLY and transiently:
        #
        #   - desktop/niri/fullscreen-focus/ mutes everything except the focused fullscreen
        #     window, and unmutes it again the moment focus moves.
        #   - ai/voxtype/ (voxtype-duck) drops every other stream to 25% while dictating.
        #
        # With persistence on, any transient state that outlives its restore (a crash, a
        # kill, a power cut) is written down as if the user had chosen it, and then applied
        # to that application forever. It also leaks sideways while everything is working:
        # muting one browser window saves "this browser is muted", so the NEXT stream that
        # browser opens starts muted. Both present as "audio randomly stopped working".
        #
        # The trade-off, stated plainly: manually setting an app's volume in a mixer no
        # longer survives a restart of that app. Master sink volume, device routing and
        # default-device choices are unaffected (different WirePlumber state files). Flip
        # this back by removing the block if per-app volume memory is worth more than
        # deterministic audio.
        services.pipewire.wireplumber.extraConfig."51-no-stream-restore" = {
          "wireplumber.settings"."node.stream.restore-props" = false;
        };

        # Bring every output up at 50%, and do not remember what it was last set to.
        #
        # WirePlumber saves each device route's volume, mute and channel map to
        # ~/.local/state/wireplumber/default-routes and reapplies it whenever that route
        # comes back: at login, on a replug, on a profile switch. That is the device-level
        # twin of the stream persistence turned off above, and it fails the same way. Any
        # level a transient event leaves behind becomes the level the speakers come up at
        # next boot, and a sink last used for something loud is loud again before anything
        # is playing.
        #
        # `device.restore-routes = false` unregisters WirePlumber's STORE hook as well as
        # its restore hook (scripts/device/state-routes.lua, toggleState), so no route state
        # is written either. Route SELECTION then falls to find-best-routes.lua, which picks
        # by availability and priority; jack detection still moves output between speakers
        # and headphones, so what is actually lost is remembering a route chosen by hand on
        # a card offering several. `device.restore-profile` is a separate setting and is
        # left on, so the card keeps its analog-stereo+input:analog-stereo profile.
        #
        # 0.125 is LINEAR and 50% is not. wpctl - and Noctalia's bar, which reads
        # `wpctl get-volume` - both show the cubic scale, so the number a person sees is the
        # cube root: 0.5^3 = 0.125. Sources take device.routes.default-source-volume instead
        # and are unaffected by this line (audio/mic-gain.nix pins the analog mic there).
        # PipeWire's null sinks, Sunshine's included, have no device route at all and still
        # come up at 1.0, which is what a capture path wants.
        #
        # The trade-off: a volume set by hand no longer outlives the session it was set in.
        services.pipewire.wireplumber.extraConfig."51-default-sink-volume" = {
          "wireplumber.settings" = {
            "device.restore-routes" = false;
            "device.routes.default-sink-volume" = 0.125;
          };
        };
      };
    };
}
