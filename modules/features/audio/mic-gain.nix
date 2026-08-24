# Capture gain staging for the on-board HDA analog microphone input.
#
# WirePlumber's stock default source volume is 1.0, which on an HDA analog mic path does
# not mean "100% of something sane". PipeWire's ACP merges the codec's Capture element
# (-17.25..+30 dB) and its Mic Boost element (0..+30 dB) into a single slider, so 1.0 is
# +60 dB of analog gain and even 0.75 is +50 dB. A motherboard mic jack amplified that
# hard hisses: the analog noise floor comes up with the voice.
#
# ACP also fills that slider from the wrong end for noise. It pins the ADC's Capture
# element at its +30 dB maximum for every slider position down to roughly 0.30 and only
# starts backing it off below that, so there is no position that pairs a low ADC gain
# with a modest boost. Turning the whole slider down is the only lever, which is why this
# sets one low value instead of trying to split the two elements.
#
# The value is LINEAR. wpctl's scale is cubic, so do not paste a wpctl number in here:
# WirePlumber's own sink default of 0.064 is 0.4 cubed, and this 0.008 is 0.2 cubed.
# It measures as +18 dB total analog gain (Capture +18.00 dB, Mic Boost 0 dB).
#
# That is deliberately ~5 dB below the level at which speech sits nicely, to leave
# the converter headroom for a shout: at +23 dB a single plosive already touched
# full scale, and clipping happens here, ahead of anything software can undo. The
# 5 dB comes back as digital makeup after the suppressor (audio/mic-denoise.nix),
# which is free: noise on this input tracks gain 1:1, so it originates in the mic
# and preamp rather than the converter, and moving gain across the converter
# changes the signal-to-noise ratio not at all.
#
# This is a default, not a lock: a mixer can move it at any time. It does not persist,
# though. audio/pipewire.nix turns device route state off, so there is never a saved input
# level to outrank this rule, and every session and every replug starts from it again.
{
  flake.modules.nixos.audio =
    { config, lib, ... }:
    {
      config = lib.mkIf config.my.roles.graphical {
        services.pipewire.wireplumber.extraConfig."51-mic-capture-gain" = {
          "monitor.alsa.rules" = [
            {
              # Matched by regex rather than this board's exact device name so a PCI
              # renumber does not silently drop the rule and hand the mic back its +50 dB.
              # USB and Bluetooth mics carry their own sane ranges and are deliberately
              # not matched; on the PCI sound devices that have no input route at all
              # (the GPU HDMI codecs) the property is simply never read.
              matches = [ { "device.name" = "~alsa_card\\.pci-.*"; } ];
              actions.update-props = {
                "device.routes.default-source-volume" = 0.008;
              };
            }
          ];
        };
      };
    };
}
