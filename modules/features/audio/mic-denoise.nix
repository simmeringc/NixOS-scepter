# Microphone processing: a PipeWire filter-chain wrapping the mic in a virtual source
# ("rnnoise_source", media.class Audio/Source) that high-passes the input, runs
# librnnoise's LADSPA noise suppressor, then puts back the level that suppressor costs.
# It carries a priority.session above the ALSA
# source's, so it is the system default microphone and every consumer gets the processed
# signal without configuring anything. The raw ALSA source stays selectable for the cases
# RNNoise is wrong for, which is anything that is not speech: it is a speech-trained
# model and will mangle an instrument or a room recording. Voxtype dictates from this
# source (ai/voxtype/config.toml sets [audio] device accordingly).
#
# Being the default means the chain runs whenever anything holds the mic open, not only
# during voxtype's push-to-talk. node.passive still keeps it idle when nothing is
# recording, and the cost while it runs is roughly 1% of one core.
#
# Gain staging happens before any of this and is a separate concern: audio/mic-gain.nix.
# If the mic hisses, look there first. RNNoise suppressing 40 dB of avoidable hiss is not
# the same as not generating it, and it costs voice quality to do so.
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
                      # Ahead of RNNoise, which is trained on speech and has no useful
                      # answer for the low-frequency rumble an analog mic jack picks up
                      # (desk knocks, case fans, plosives). Measured on this input, the
                      # 20-60 Hz band sat well above everything else. Second order at
                      # 90 Hz is 14 dB down at 40 Hz and 3 dB down by 125 Hz, which
                      # removes that without reaching into speech. Q 0.707 is
                      # Butterworth: flat, no resonant peak at the corner.
                      type = "builtin";
                      name = "highpass";
                      label = "bq_highpass";
                      control = {
                        "Freq" = 90.0;
                        "Q" = 0.707;
                      };
                    }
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
                    {
                      # Makes up two separate losses. RNNoise costs a steady 6-7 dB on
                      # speech, flat to within 1.5 dB from 100 Hz to 8 kHz, so it is a
                      # level drop rather than a change in timbre; and the capture level
                      # is set ~5 dB low on purpose to keep converter headroom
                      # (audio/mic-gain.nix). Mult 3.5 is +10.9 dB, which covers both and
                      # lands speech peaks near -9 dBFS. Raising it does not buy loudness
                      # so much as eat that headroom back, since the clipping it protects
                      # against happens upstream at the converter, where this cannot
                      # reach. The gain sits after the suppressor, so it costs no noise.
                      type = "builtin";
                      name = "makeup";
                      label = "linear";
                      control = {
                        "Mult" = 3.5;
                        "Add" = 0.0;
                      };
                    }
                  ];
                  # With more than one node the graph needs explicit links; the ports left
                  # unconnected here (highpass:In, makeup:Out) become the filter's own
                  # capture and playback ports.
                  links = [
                    {
                      output = "highpass:Out";
                      input = "rnnoise:Input";
                    }
                    {
                      output = "rnnoise:Output";
                      input = "makeup:In";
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
                  # Above the on-board ALSA source's 2009, so a machine with no saved
                  # choice picks this as the default microphone. WirePlumber's remembered
                  # default (default.configured.audio.source) outranks priority entirely,
                  # so on a machine that already has one this only takes effect after a
                  # `wpctl set-default` picks rnnoise_source once.
                  "priority.session" = 3000;
                };
              };
            }
          ];
        };
      };
    };
}
