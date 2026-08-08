# RNNoise microphone denoising: a PipeWire filter-chain wrapping the default mic in a
# virtual source ("rnnoise_source", media.class Audio/Source) that runs librnnoise's
# LADSPA noise suppressor. Consumers that pick this source get speech with background
# noise (fans, keyboard clatter, room hum, speaker bleed) suppressed; the raw mic stays
# untouched and remains the system default for everything else. Voxtype dictates from
# this source (ai/voxtype/config.toml sets [audio] device accordingly).
#
# node.passive keeps the filter idle until something actually records from it, so there
# is no always-on DSP cost: with voxtype's push-to-talk this means RNNoise only runs
# while the hotkey is held.
{
  flake.modules.nixos.audio =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      # nixpkgs' librnnoise_ladspa.so ships with NO runpath but links libstdc++,
      # libatomic, and libgcc_s, so PipeWire's dlopen fails with "No such file or
      # directory" (the ENOENT is the unresolvable dependency, not the plugin file) and
      # pipewire.service dies on the then-unloadable mandatory filter-chain module.
      # Re-ship the .so with an rpath to gcc's runtime libs so it self-resolves.
      rnnoiseLadspa =
        pkgs.runCommand "rnnoise-plugin-ladspa-rpath"
          {
            nativeBuildInputs = [ pkgs.patchelf ];
          }
          ''
            mkdir -p $out/lib/ladspa
            cp ${pkgs.rnnoise-plugin}/lib/ladspa/librnnoise_ladspa.so $out/lib/ladspa/
            chmod +w $out/lib/ladspa/librnnoise_ladspa.so
            patchelf --set-rpath ${pkgs.lib.makeLibraryPath [ pkgs.stdenv.cc.cc.lib ]} \
              $out/lib/ladspa/librnnoise_ladspa.so
          '';

      # The stream rule shared by both pipewire client configs below.
      voxtypeToRnnoise = {
        "stream.rules" = [
          {
            matches = [ { "node.name" = "alsa_capture..voxtype-wrapped"; } ];
            actions = {
              update-props = {
                "target.object" = "rnnoise_source";
              };
            };
          }
        ];
      };
    in
    {
      config = lib.mkIf config.my.roles.graphical {
        # PipeWire 1.6's LADSPA loader never dlopens an absolute plugin path directly: it
        # only accepts a path inside one of the LADSPA_PATH search directories, else it
        # mangles it into "<dir>/<path>.so" and fails with ENOENT even though the file
        # exists (spa/plugins/filter-graph/plugin_ladspa.c, load_ladspa_plugin). So the
        # plugin below is referenced by NAME, and this option (which aggregates the
        # packages' lib/ladspa dirs and sets LADSPA_PATH on the pipewire user unit) makes
        # the name resolvable.
        services.pipewire.extraLadspaPackages = [ rnnoiseLadspa ];

        # Route voxtype's capture stream to the denoised source. Voxtype cannot pick a
        # PipeWire node itself (it enumerates ALSA device names, where node names are
        # invisible), so its config records from "default" and this stream rule retargets
        # the stream. stream.rules is a PIPEWIRE CLIENT config section (client.conf,
        # applied by the pipewire-alsa library at stream creation), NOT a WirePlumber
        # section: WirePlumber silently ignores it. (client-rt.conf is gone upstream, so
        # client.conf covers all clients.) Matched by node.name: voxtype captures as
        # "alsa_capture..voxtype-wrapped" (the wrapped binary's name); its cue-playback
        # stream is alsa_playback.*, deliberately not matched.
        services.pipewire.extraConfig.client."51-voxtype-rnnoise" = voxtypeToRnnoise;

        services.pipewire.extraConfig.pipewire."99-mic-denoise" = {
          "context.modules" = [
            {
              name = "libpipewire-module-filter-chain";
              args = {
                "node.description" = "RNNoise denoised microphone";
                "media.name" = "RNNoise denoised microphone";
                "filter.graph" = {
                  nodes = [
                    {
                      type = "ladspa";
                      name = "rnnoise";
                      # By name, resolved via LADSPA_PATH (see extraLadspaPackages above).
                      plugin = "librnnoise_ladspa";
                      label = "noise_suppressor_mono";
                      control = {
                        # 0% = never hard-mute: pure spectral denoising, no gate. The
                        # 50% default gate clipped word onsets and quiet word tails,
                        # which degraded dictation accuracy noticeably.
                        "VAD Threshold (%)" = 0.0;
                        "VAD Grace Period (ms)" = 200;
                      };
                    }
                  ];
                };
                "capture.props" = {
                  "node.name" = "capture.rnnoise_source";
                  "node.passive" = true;
                  "audio.rate" = 48000;
                };
                "playback.props" = {
                  "node.name" = "rnnoise_source";
                  "media.class" = "Audio/Source";
                  "audio.rate" = 48000;
                };
              };
            }
          ];
        };
      };
    };
}
