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
      };
    };
}
