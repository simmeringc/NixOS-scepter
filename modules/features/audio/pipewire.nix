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
      };
    };
}
