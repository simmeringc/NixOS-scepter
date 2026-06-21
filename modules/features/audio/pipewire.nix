# Audio via PipeWire (replacing PulseAudio).
{
  flake.modules.nixos.audio = {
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
}
